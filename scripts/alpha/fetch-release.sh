#!/usr/bin/env bash
# Download the pinned OpenBSD release files and accept each one only if
#   1. its hash is in a SHA256.sig that verifies under the release key
#      stored in upstream/, and
#   2. its hash equals the line in upstream/SHA256.lock, if there is one.
# The first verified download of a file adds its line to the lock file.
#
# Nothing is unpacked or run here. A file that fails is deleted.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

usage() {
	cat >&2 <<USAGE
usage: ${0##*/} [--offline] [SET...]
  SET is one of: install (install$RELN.img), source (sys.tar.gz, src.tar.gz),
  errata (patches/$REL.tar.gz), sets (base$RELN.tgz, man$RELN.tgz: the
  unchanged userland of the alpha image; bsd.rd: the install kernel that
  make-ramdisk.sh changes). Default: install source errata.
  --offline  download nothing; verify what is already in $DL
USAGE
	exit 2
}

offline=false
sets=()
for arg in "$@"; do
	case $arg in
	--offline) offline=true ;;
	install|source|errata|sets) sets+=("$arg") ;;
	*) usage ;;
	esac
done
[ ${#sets[@]} -gt 0 ] || sets=(install source errata)

need curl sha256sum
SIGNIFY=$(signify_cmd)
BASE_KEY=$UPSTREAM/openbsd-$RELN-base.pub
[ -s "$BASE_KEY" ] || die "no release key at $BASE_KEY"
LOCK=$UPSTREAM/SHA256.lock
mkdir -p "$DL"

# fetch URL FILE: download to FILE.part, then rename. Refuses a redirect to
# another scheme, caps the size, and reports the proxy's message on a 403.
fetch() {
	local url=$1 out=$2 code
	$offline && { [ -s "$out" ] || die "--offline and $out is missing"; return 0; }
	[ -s "$out" ] && return 0
	note "fetching $url"
	code=$(curl --silent --show-error --location --proto '=https' \
	    --proto-redir '=https' --max-filesize 2147483648 --retry 3 \
	    --retry-delay 5 --output "$out.part" --write-out '%{http_code}' \
	    "$url") || { rm -f "$out.part"; die "download failed: $url"; }
	if [ "$code" != 200 ]; then
		echo "--- answer from the server or the sandbox proxy:" >&2
		head -c 600 "$out.part" >&2 || true
		echo >&2
		rm -f "$out.part"
		die "HTTP $code for $url"
	fi
	mv "$out.part" "$out"
}

# signed_hash SIGFILE NAME: print NAME's hash from a verified SHA256.sig.
# The signature is checked on every call; the list is never trusted unsigned.
signed_hash() {
	local sig=$1 name=$2 list
	list=$($SIGNIFY -V -e -p "$BASE_KEY" -x "$sig" -m - 2>/dev/null) ||
	    die "signature of $sig does not verify under $BASE_KEY"
	printf '%s\n' "$list" | awk -v n="$name" '
	    $1 == "SHA256" && $2 == "(" n ")" && $3 == "=" { print $4; found = 1 }
	    END { exit found ? 0 : 1 }' ||
	    die "$name is not listed in $sig"
}

# accept DIRKEY NAME FILE SIGFILE: both checks, then record.
accept() {
	local key=$1 name=$2 file=$3 sig=$4 want have locked
	want=$(signed_hash "$sig" "$name")
	have=$(sha256_of "$file")
	if [ "$want" != "$have" ]; then
		rm -f "$file"
		die "$name: hash $have is not the signed hash $want; file deleted"
	fi
	locked=$(awk -v k="$key" '$2 == k { print $1 }' "$LOCK")
	if [ -n "$locked" ]; then
		[ "$locked" = "$have" ] ||
		    die "$key: verified hash $have differs from the locked $locked.
A validly signed file changed upstream, or the lock is wrong. Nothing was
accepted. Look into it before editing $LOCK."
		note "ok: $key (signed and locked)"
	else
		printf '%s  %s\n' "$have" "$key" >>"$LOCK"
		LC_ALL=C sort -k2 -o "$LOCK" "$LOCK"
		note "ok: $key (signed; first use, hash added to upstream/SHA256.lock)"
	fi
}

# The two signature files are small and change only if the release is
# re-signed, so they are locked as well, by hash of the whole file.
get_sig() {
	local url=$1 out=$2 key=$3 have locked
	fetch "$url" "$out"
	$SIGNIFY -V -e -p "$BASE_KEY" -x "$out" -m /dev/null >/dev/null 2>&1 ||
	    { rm -f "$out"; die "$url does not verify under $BASE_KEY; deleted"; }
	have=$(sha256_of "$out")
	locked=$(awk -v k="$key" '$2 == k { print $1 }' "$LOCK")
	if [ -n "$locked" ]; then
		[ "$locked" = "$have" ] || die "$key differs from the locked copy"
	else
		printf '%s  %s\n' "$have" "$key" >>"$LOCK"
		LC_ALL=C sort -k2 -o "$LOCK" "$LOCK"
	fi
}

arch_sig=$DL/$REL-$ARCH-SHA256.sig
rel_sig=$DL/$REL-SHA256.sig

for set in "${sets[@]}"; do
	case $set in
	install)
		get_sig "$MIRROR/$REL/$ARCH/SHA256.sig" "$arch_sig" "$REL/$ARCH/SHA256.sig"
		fetch "$MIRROR/$REL/$ARCH/install$RELN.img" "$DL/install$RELN.img"
		accept "$REL/$ARCH/install$RELN.img" "install$RELN.img" \
		    "$DL/install$RELN.img" "$arch_sig"
		;;
	sets)
		get_sig "$MIRROR/$REL/$ARCH/SHA256.sig" "$arch_sig" "$REL/$ARCH/SHA256.sig"
		for f in base$RELN.tgz man$RELN.tgz bsd.rd; do
			fetch "$MIRROR/$REL/$ARCH/$f" "$DL/$f"
			accept "$REL/$ARCH/$f" "$f" "$DL/$f" "$arch_sig"
		done
		;;
	source)
		get_sig "$MIRROR/$REL/SHA256.sig" "$rel_sig" "$REL/SHA256.sig"
		for f in sys.tar.gz src.tar.gz; do
			fetch "$MIRROR/$REL/$f" "$DL/$f"
			accept "$REL/$f" "$f" "$DL/$f" "$rel_sig"
		done
		;;
	errata)
		# Every patch inside carries its own signature, checked when it
		# is applied (apply-patches.sh). The archive itself is unsigned,
		# so it is only locked, and it legitimately grows: a changed
		# hash is reported, not refused.
		rm -f "$DL/errata-$REL.tar.gz.new"
		if ! $offline; then
			code=$(curl --silent --show-error --location --proto '=https' \
			    --proto-redir '=https' --max-filesize 268435456 \
			    --output "$DL/errata-$REL.tar.gz.new" \
			    --write-out '%{http_code}' "$MIRROR/patches/$REL.tar.gz") || code=000
			if [ "$code" = 200 ]; then
				mv "$DL/errata-$REL.tar.gz.new" "$DL/errata-$REL.tar.gz"
			else
				rm -f "$DL/errata-$REL.tar.gz.new"
				note "no errata archive (HTTP $code): building the release without errata"
			fi
		fi
		if [ -s "$DL/errata-$REL.tar.gz" ]; then
			note "errata archive: $(sha256_of "$DL/errata-$REL.tar.gz") (each patch is verified when applied)"
		fi
		;;
	esac
done
