#!/usr/bin/env bash
# Make the PukaraBSD install kernel in the builder guest: OpenBSD's bsd.rd
# with a ramdisk that trusts only our release key (stages A3 and A8).
#
#   make-ramdisk.sh
#
# In the alpha the key is the TEST key build/test-keys/pukara-test-release.pub.
# Only the public key goes into the guest. The result is
# build/work/ramdisk-out/bsd.rd, beside install.sub.diff, the listings of
# /etc/signify before and after, and removed-keys.txt.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -eq 0 ] || die "usage: ${0##*/}"

"$ALPHA_DIR/fetch-release.sh" --offline sets >/dev/null 2>&1 ||
    die "bsd.rd is not verified: run fetch-release.sh sets"

key_name=pukara-test-release.pub
key=$KEYS/$key_name
[ -s "$key" ] || die "no public release key at $key: run make-test-keys.sh"
head -1 "$key" | grep -q '^untrusted comment: .*public key$' ||
    die "$key does not look like a signify public key"

# This job needs no compiled tree, so it runs over the clean builder by default.
export PUKARA_BUILDER=${PUKARA_BUILDER-clean}

name=ramdisk
job=$WORK/$name
out=$WORK/$name-out
rm -rf "$job" "$out"
mkdir -p "$job"
cp "$ALPHA_DIR/jobs/ramdisk.sh" "$job/job.sh"
cp "$DL/bsd.rd" "$UPSTREAM/SHA256.lock" "$job/"
cp "$key" "$job/$key_name"
{
	echo "REL=$REL"
	echo "RELN=$RELN"
	echo "ARCH=$ARCH"
	echo "KEY_NAME=$key_name"
} >"$job/job.conf"

python3 "$ALPHA_DIR/builder.py" job "$job" --name "$name" --out "$out" \
    --out-mb 64 --memory "${PUKARA_MEMORY:-2G}" --smp "${PUKARA_SMP:-2}" \
    --timeout 3600

[ -s "$out/bsd.rd" ] || die "the job brought back no bsd.rd; see $out/job.log"
note "made $out/bsd.rd ($(sha256_of "$out/bsd.rd"))"
