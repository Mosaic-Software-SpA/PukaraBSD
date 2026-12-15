#!/usr/bin/env bash
# SPDX-License-Identifier: ISC
#
# Copyright (c) 2026 Mosaic Software SpA
#
# Permission to use, copy, modify, and distribute this software for any
# purpose with or without fee is hereby granted, provided that the above
# copyright notice and this permission notice appear in all copies.
#
# THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
# WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
# MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
# ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
# WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
# ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
# OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
#
# mint-agent-token.sh: give an agent sandbox one hour of write access.
#
# Decision AV (docs/plans/23-build-release.md): agents reach the repository
# host through a GitHub App. This script runs on the maintainer's machine,
# never in a sandbox. It has the App's private key make one signature,
# exchanges that for an installation token limited to one repository and
# two permissions, checks that the host granted no more than that, and
# hands the token to the sandbox proxy.
#
# The App's key is used in one of two ways.
#
# 1. --encrypted-key FILE (in use now). The key is a file encrypted to an
#    OpenPGP key whose private half is on a person's hardware token. gpg
#    asks that token to decrypt it, which needs the token's PIN, and the
#    key goes down a pipe to openssl for one signature. It is never written
#    to disk in the clear and this script never holds it. Afterwards the
#    token is made to forget its PIN; if that cannot be done, nothing is
#    sent and the person is told to unplug the token. Weaker than way 2:
#    for that moment the key is in this machine's memory, and no touch is
#    involved unless the token demands one for decryption.
#
# 2. A hardware token that holds the App's key itself (the target). The
#    key is never read: the token signs through PKCS#11 after a PIN and a
#    touch. More than one token may be plugged in, and a PIN typed at the
#    wrong one uses up one of that token's tries, so the choice is never
#    left to chance. The App key's slot carries a certificate with a known
#    name, and certificates can be read without a PIN. Only the one token
#    that has it is asked for a PIN; every other token is read, never
#    logged in to and never written to.
#
# What else exists on this machine is a request credential that lives ten
# minutes and an access token that lives one hour. Both are kept in a
# private directory in memory-backed storage where the system has one, and
# removed on exit.
#
# Usage:
#   mint-agent-token.sh --client-id ID --sandbox NAME --encrypted-key FILE
#   mint-agent-token.sh --client-id ID --sandbox NAME        (hardware token)
#   add --print to write the token to standard output instead of calling sbx
#
# The sandbox usually still holds the last token, expired or not. The new
# one replaces it: the script calls `sbx secret set --force`. With
# --no-force it does not, and a refusal by sbx then ends the way any other
# failure of sbx does: the new token is revoked and nothing is stored.
#
# Options (some also have an environment variable):
#   --client-id ID        the App's client ID             PUKARA_APP_CLIENT_ID
#   --sandbox NAME        sandbox that receives the token PUKARA_SANDBOX
#   --encrypted-key FILE  the App's key, OpenPGP-encrypted PUKARA_APP_KEY_FILE
#   --repo OWNER/NAME     repository to limit the token to
#                         (default Mosaic-Software-SpA/PukaraBSD)
#   --print               write the token to standard output; do not call sbx
#   --no-force            do not replace a secret the sandbox already holds
#  For way 2 only:
#   --key-id HEX          PKCS#11 id of the key (default 02, which is the
#                         PIV signature slot 9c under OpenSC)
#                                                         PUKARA_PKCS11_KEY_ID
#   --module PATH         PKCS#11 module (default: OpenSC's)
#                                                         PUKARA_PKCS11_MODULE
#   --cert-name NAME      name (CN) on the certificate that marks the App
#                         key's token (default pukarabsd-agent)
#  For the test suite only:
#   --test-api URL        a mock of the host on the loopback address
#                         (http://127.0.0.1:PORT); nothing else is accepted
#
# Needs: openssl, curl, python3, base64; gpg and gpgconf for way 1 or
# pkcs11-tool (OpenSC) for way 2; and sbx unless --print.
#
# The environment does not steer what curl trusts: the variables that name
# another certificate store or a file for TLS session keys are cleared, so
# a machine that needs a certificate store of its own cannot use this
# script as it is. Core files are switched off for the script and what it
# starts.
#
# Known weakness: `sbx secret set` takes the token as an argument, so for
# that moment other processes of the same user can read it from the process
# list. The token is limited and short-lived, which is why this is accepted.

set -euo pipefail
umask 077
unset SSLKEYLOGFILE CURL_CA_BUNDLE SSL_CERT_FILE SSL_CERT_DIR CURL_HOME
ulimit -c 0 2>/dev/null || true

die() { printf 'mint-agent-token: %s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*" >&2; }

client_id=${PUKARA_APP_CLIENT_ID:-}
sandbox=${PUKARA_SANDBOX:-}
key_file=${PUKARA_APP_KEY_FILE:-}
repo=Mosaic-Software-SpA/PukaraBSD
key_id=${PUKARA_PKCS11_KEY_ID:-02}
module=${PUKARA_PKCS11_MODULE:-}
cert_name=pukarabsd-agent
print_only=0
force=1
# The host is fixed. Only the test suite points the script elsewhere, at a
# mock on the loopback address, and only by an option on the command line:
# a variable left behind in the environment must never be able to send a
# request credential anywhere but to the host.
api=https://api.github.com
api_version=2026-03-10

while [ $# -gt 0 ]; do
	case "$1" in
	--client-id)   client_id=${2:?}; shift 2 ;;
	--sandbox)     sandbox=${2:?}; shift 2 ;;
	--encrypted-key) key_file=${2:?}; shift 2 ;;
	--repo)        repo=${2:?}; shift 2 ;;
	--key-id)      key_id=${2:?}; shift 2 ;;
	--module)      module=${2:?}; shift 2 ;;
	--cert-name)   cert_name=${2:?}; shift 2 ;;
	--print)       print_only=1; shift ;;
	--no-force)    force=0; shift ;;
	--test-api)    api=${2:?}; shift 2 ;;
	-h|--help)
		awk '/^set -euo pipefail/ { exit }
		     /^# mint-agent-token.sh:/ { show = 1 }
		     show { sub(/^# ?/, ""); print }' "$0"
		exit 0 ;;
	*)             die "unknown option: $1" ;;
	esac
done

# Everything below goes into a URL, a JSON body or a command line, so each
# value is held to a strict pattern instead of being escaped.
[[ $client_id =~ ^[A-Za-z0-9._]+$ ]] || die "--client-id is missing or malformed"
[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "--repo must be OWNER/NAME"
[[ $key_id =~ ^([0-9A-Fa-f]{2})+$ ]] || die "--key-id must be hexadecimal"
[[ $cert_name =~ ^[A-Za-z0-9._-]+$ ]] || die "--cert-name is malformed"
if [ "$print_only" -eq 0 ]; then
	# No leading "-": the name becomes an argument of sbx.
	[[ $sandbox =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "--sandbox is missing or malformed (or use --print)"
fi
# The request credential is sent to this origin, so the whole of it is
# checked and not its beginning: "http://127.0.0.1:1@example.org" begins
# like the loopback address and is in fact example.org.
if [ "$api" = https://api.github.com ]; then
	proto='=https'
elif [[ $api =~ ^http://127\.0\.0\.1:[0-9]{1,5}$ ]]; then
	proto='=http'
else
	die "refusing to send credentials to $api"
fi
[ "$api" = https://api.github.com ] ||
	say "TEST RUN: requests go to $api and not to the repository host."

if [ -n "$key_file" ]; then
	if [ ! -f "$key_file" ] || [ ! -r "$key_file" ]; then
		die "--encrypted-key: cannot read $key_file"
	fi
	# A key in the clear must never be on disk; refuse to use one that is.
	if grep -q -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' "$key_file"; then
		die "$key_file is not encrypted. Delete that key at the host and make a new one"
	fi
fi

need="openssl curl python3 base64"
# gpgconf is what locks the OpenPGP token again, so way 1 does not start
# without it.
if [ -n "$key_file" ]; then need="$need gpg gpgconf"; else need="$need pkcs11-tool"; fi
[ "$print_only" -eq 1 ] || need="$need sbx"
for tool in $need; do
	command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed"
done

# The key file must be encrypted to a public key and to nothing else. A
# file that is merely stored in OpenPGP form, or one that a passphrase also
# opens, would be read with no token and no PIN. Listing the packets
# decrypts nothing.
if [ -n "$key_file" ]; then
	packets=$(gpg --batch --list-only --list-packets -- "$key_file" 2>/dev/null || true)
	if ! grep -q '^:pubkey enc packet:' <<<"$packets" ||
		grep -q '^:symkey enc packet:' <<<"$packets"; then
		die "$key_file is not encrypted to an OpenPGP key alone. Encrypt it to the key on the token, and to nothing else"
	fi
fi

work=$(mktemp -d "${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/mint-agent-token.XXXXXXXX")
# After a PIN has been entered, an OpenPGP token stays unlocked for
# decryption, and decryption may need no touch: any program of this user
# could then decrypt the App's key unseen. Ending GnuPG's card daemon makes
# the token forget the PIN. The daemon starts again by itself when needed.
#
# relock returns non-zero when the token may still be unlocked, and leaves
# the flag set so that the exit handler tries once more. gpgconf reports
# success even when it ended nothing, so where the process list can be
# searched, the daemons that were running are noted first and must be gone
# afterwards. Each gets a second and a half to end. A daemon that another
# program starts in the meantime is a new process that was never given the
# PIN, so it does not count.
#
# A person may have more than one GnuPG home, each with a card daemon of
# its own, and gpgconf ends only the one of the home in use. So the agent
# of that home is asked which daemon is its own, and when its answer is
# one of the daemons found, only that one has to be gone. Without such an
# answer every daemon found has to be gone. When the process list shows no
# daemon (it may run under another name) the agent's answer is the one
# that has to be gone.
#
# A token cannot have been unlocked without a card daemon. So when none is
# found by either means, relock returns 2: nothing is known to be locked.
# The caller decides what that means; after a decryption that succeeded it
# means the key was read without the token, or the daemon is out of sight,
# and nothing is sent.
#
# That holds only when the process list was in fact searched. pgrep exits
# with status 1 when nothing matches; with any other failure it has not
# told us anything, and neither has a machine without pgrep. Then, unless
# the agent names its daemon, relock returns 1 and the flag stays set: the
# token may be unlocked, whether the decryption succeeded or not.
unlocked=0
relock() {
	[ "$unlocked" -eq 1 ] || return 0
	local found='' own='' before pid try searched=0 status=0
	if command -v pgrep >/dev/null 2>&1; then
		found=$(pgrep -u "$(id -u)" -x scdaemon 2>/dev/null) || status=$?
		case $status in
		0) searched=1 ;;
		1) searched=1; found='' ;;
		*) found='' ;;
		esac
	fi
	if command -v gpg-connect-agent >/dev/null 2>&1; then
		own=$(gpg-connect-agent --no-autostart 'scd getinfo pid' /bye 2>/dev/null |
			sed -n 's/^D \([0-9][0-9]*\)$/\1/p' | head -n 1) || own=''
	fi
	before=$found
	if [ -n "$own" ]; then
		if [ -z "$found" ]; then
			before=$own
		else
			for pid in $found; do
				if [ "$pid" = "$own" ]; then
					before=$own
					break
				fi
			done
		fi
	fi
	gpgconf --kill scdaemon >/dev/null 2>&1 || return 1
	if [ -z "$before" ]; then
		[ "$searched" -eq 1 ] || return 1
		return 2
	fi
	for pid in $before; do
		[[ $pid =~ ^[0-9]+$ ]] || continue
		for try in 1 2 3 4; do
			kill -0 "$pid" 2>/dev/null || break
			[ "$try" -lt 4 ] || return 1
			sleep 0.5
		done
	done
	unlocked=0
}
# The token is locked first and the files are removed second, and neither
# step is skipped because the other failed.
cleanup() {
	set +e
	if ! relock; then
		say "WARNING: the OpenPGP token may still be unlocked. Unplug it now."
	fi
	rm -rf "$work"
}
trap cleanup EXIT
# A signal must not end the script while gpg is still asking for the PIN:
# gpg would carry on, and unlock the token after the exit handler had
# already run. With a trap set, bash lets the command in the foreground
# finish before it acts on the signal, so the lock comes after the unlock.
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

b64url() { base64 | tr -d '\n=' | tr '+/' '-_'; }

# curl wrapper: ignores ~/.curlrc, never follows redirects, and takes the
# credential from a file so that it does not appear in the process list.
# Prints the HTTP status; the body goes to the file named first.
api_call() {
	local out=$1 auth=$2
	shift 2
	curl -q -sS --proto "$proto" --max-time 30 \
		-o "$out" -w '%{http_code}' \
		-H "Accept: application/vnd.github+json" \
		-H "X-GitHub-Api-Version: $api_version" \
		-H "@$auth" "$@"
}

# Revoke the installation token, if one was received. Returns non-zero when
# the host did not confirm it.
revoke_token() {
	[ -s "$work/token" ] || return 0
	local revoked
	{ printf 'Authorization: Bearer '; cat "$work/token"; printf '\n'; } > "$work/auth-token"
	revoked=$(api_call /dev/null "$work/auth-token" -X DELETE "$api/installation/token") || revoked=failed
	[[ $revoked =~ ^[0-9]{3}$ ]] || revoked=failed
	say "Revoking the token: HTTP $revoked (204 means revoked)."
	[ "$revoked" = 204 ]
}
not_revoked="WARNING: the token was not revoked. It stays valid for up to an hour; suspend the App's installation at the host if that matters."

# Show a reply from the host on the terminal: its first few hundred bytes,
# with everything but plain printable characters replaced. Whatever the
# host sends is data, and a terminal acts on control sequences.
show_reply() {
	python3 -I -c '
import re, sys
try:
    text = open(sys.argv[1], "rb").read(600).decode("ascii", "replace")
except OSError:
    sys.exit(0)
print(re.sub(r"[^ -~\n]", "?", text).rstrip())' "$1" >&2 || true
}

# Read one value out of a JSON file. Python runs isolated (-I) and the file
# is data only. The value is printed as it is: callers check it before use.
json_get() {
	python3 -I -c '
import json, sys
try:
    doc = json.load(open(sys.argv[1]))
    for key in sys.argv[2:]:
        doc = doc[key]
except Exception:
    sys.exit(1)
print(doc)' "$@"
}

# ---- 1. The request credential: a JWT signed with the App's key ----------

now=$(date +%s)
header=$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)
# Issued a minute in the past to allow for clock drift; valid nine minutes
# from now. The host accepts at most ten.
claims=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' \
	$((now - 60)) $((now + 540)) "$client_id" | b64url)
printf '%s.%s' "$header" "$claims" > "$work/signing-input"

# Way 1: the key is decrypted by a person's OpenPGP token and goes straight
# down a pipe to openssl. Nothing is written to disk and the key is never
# in a variable of this script.
sign_with_encrypted_key() {
	say "Decrypting the App's key with your OpenPGP token; it will ask for its PIN."
	if [ -t 0 ]; then
		GPG_TTY=$(tty)
		export GPG_TTY
	fi
	unlocked=1
	local failed=0
	# A pipeline and not a process substitution: with pipefail set, a failure
	# of gpg counts even when it had already written a key out.
	gpg --quiet --decrypt -- "$key_file" |
		openssl dgst -sha256 -sign /dev/stdin \
			-out "$work/signature" "$work/signing-input" >&2 || failed=1
	# Lock the token again at once, not when the script ends.
	local locked=0
	relock || locked=$?
	if [ "$failed" -ne 0 ]; then
		rm -f "$work/signature"
		case $locked in
		0) die "could not decrypt the App's key, or could not sign with it" ;;
		2)
			# No card daemon ran, so no token was unlocked.
			unlocked=0
			die "could not decrypt the App's key, or could not sign with it" ;;
		*) die "could not decrypt the App's key, and the OpenPGP token could not be locked again: unplug it now. Nothing was sent to the host" ;;
		esac
	fi
	case $locked in
	0) ;;
	2) die "the key was decrypted, yet no card daemon can be found, so the OpenPGP token could not be locked again: unplug it now. Nothing was sent to the host. Check that the file is encrypted to the key on the token" ;;
	*) die "the OpenPGP token could not be locked again: unplug it now. Nothing was sent to the host" ;;
	esac
}

# Way 2: a hardware token holds the key and signs through PKCS#11.
sign_with_token() {
	# pkcs11-tool reads the PIN itself, with echo turned off; this script never
	# sees it. Its messages go to standard error so that --print leaves
	# standard output clean, which means both of these must be the terminal.
	if [ ! -t 0 ] || [ ! -t 2 ]; then
		die "run this from a terminal: the token's PIN is asked for and read there"
	fi

	# GnuPG's card daemon holds a token exclusively while it runs; ask it to
	# let go. It starts again by itself the next time gpg needs the card.
	if command -v gpgconf >/dev/null 2>&1; then
		gpgconf --kill scdaemon >/dev/null 2>&1 || true
	fi

	p11=(pkcs11-tool)
	[ -z "$module" ] || p11+=(--module "$module")

	# Which token holds the App's key? Look at every token that is present,
	# without logging in to any of them, for a certificate with the expected
	# name on the expected key id.
	matches=()
	slots=$("${p11[@]}" --list-token-slots 2>/dev/null |
		sed -n 's/^Slot [0-9]* (\(0x[0-9a-fA-F]*\)).*/\1/p') || true
	for candidate in $slots; do
		cert=$work/cert-$candidate.der
		"${p11[@]}" --slot "$candidate" --read-object --type cert --id "$key_id" \
			--output-file "$cert" >/dev/null 2>&1 || continue
		[ -s "$cert" ] || continue
		subject=$(openssl x509 -inform DER -in "$cert" -noout -subject -nameopt RFC2253 2>/dev/null) || continue
		if [ "$subject" = "subject=CN=$cert_name" ]; then
			matches+=("$candidate")
		fi
	done
	if [ "${#matches[@]}" -eq 0 ]; then
		say "Hint: is the token plugged in, and is the smartcard service running"
		say "(for example: sudo systemctl start pcscd.socket)?"
		die "no token holds a certificate named $cert_name on key id $key_id; no PIN was asked for"
	fi
	if [ "${#matches[@]}" -gt 1 ]; then
		die "${#matches[@]} tokens hold a certificate named $cert_name; leave one plugged in. No PIN was asked for"
	fi
	slot=${matches[0]}
	fingerprint=$(openssl x509 -inform DER -in "$work/cert-$slot.der" -noout -pubkey |
		openssl pkey -pubin -outform DER | openssl sha256 -binary | base64)
	say "Using the token whose key has the fingerprint SHA256:$fingerprint"
	say "(the repository host shows the same value beside the App's key)."

	sign=("${p11[@]}" --slot "$slot" --sign --mechanism SHA256-RSA-PKCS --id "$key_id" --login
		--input-file "$work/signing-input" --output-file "$work/signature")

	say "Signing the request with the hardware token."
	say "Enter the token's PIN when asked (it may be asked twice), then touch the token."
	if ! "${sign[@]}" >&2; then
		die "the hardware token did not sign"
	fi
}

if [ -n "$key_file" ]; then
	sign_with_encrypted_key
else
	sign_with_token
fi
[ -s "$work/signature" ] || die "no signature was produced"

{
	printf 'Authorization: Bearer %s.%s.' "$header" "$claims"
	b64url < "$work/signature"
	printf '\n'
} > "$work/auth-app"

# ---- 2. Find the installation on the repository -------------------------

# The host answers 404 when it accepts the signature but the App has no
# installation that covers the repository. The same credential may ask
# which App this is and where it is installed, so say what is wrong and
# how to mend it. Text taken from the replies is cut down to plain
# characters before it is shown, because it ends up on a terminal.
explain_missing_installation() {
	local got_app got_list
	got_app=$(api_call "$work/app.json" "$work/auth-app" "$api/app") || got_app=failed
	got_list=$(api_call "$work/installations.json" "$work/auth-app" \
		"$api/app/installations?per_page=100") || got_list=failed
	if [ "$got_app" = 200 ] && [ "$got_list" = 200 ] &&
		python3 -I - "$work/app.json" "$work/installations.json" "$repo" >&2 <<'EOF'
import json, re, sys

def plain(value):
    return re.sub(r"[^A-Za-z0-9._/:-]", "?", str(value))[:200]

def login(doc, key):
    part = doc.get(key)
    return str(part.get("login", "")) if isinstance(part, dict) else ""

app = json.load(open(sys.argv[1]))
installs = json.load(open(sys.argv[2]))
owner, name = sys.argv[3].split("/")
if not isinstance(app, dict) or not isinstance(installs, list):
    sys.exit(1)
installs = [i for i in installs if isinstance(i, dict)]
slug, app_owner = plain(app.get("slug", "")), login(app, "owner")
if not slug or not app_owner:
    sys.exit(1)

print("The host knows the App %s, owned by %s, but the App has no installation"
      % (slug, plain(app_owner)))
print("that covers %s/%s." % (owner, name))

here = [i for i in installs if login(i, "account").lower() == owner.lower()]
for inst in here:
    url = str(inst.get("html_url", ""))
    where = url if re.fullmatch(r"https://github\.com/[A-Za-z0-9._/-]+", url) else "the App's settings"
    if inst.get("suspended_at"):
        print("Its installation on %s is suspended. Lift the suspension at:" % owner)
    elif inst.get("repository_selection") == "selected":
        print("It is installed on %s, but %s is not among the repositories selected." % (owner, name))
        print("Add the repository at:")
    else:
        print("It is installed on every repository of %s, yet the host finds none" % owner)
        print("named %s. Check the --repo value, then look at:" % name)
    print("  " + where)
if not here:
    others = sorted({plain(login(i, "account")) for i in installs})
    if others:
        print("It is installed on %s, not on %s." % (", ".join(others), owner))
    else:
        print("It is not installed anywhere yet. Creating an App does not install it.")
    if app_owner.lower() != owner.lower():
        print("The App belongs to %s, not to %s. An App set to \"Only on this account\""
              % (plain(app_owner), owner))
        print("can be installed only on the account that owns it. Move it to %s" % owner)
        print("(the App's settings, Advanced, Transfer ownership), or delete it and")
        print("create it again from the settings of %s. Then install it:" % owner)
    else:
        print("Install it:")
    print("  https://github.com/apps/%s/installations/new" % slug)
    print("choose %s, then \"Only select repositories\" and %s." % (owner, name))

# What the App may do at most; a token can never be given more than this.
perms = app.get("permissions")
if isinstance(perms, dict):
    asked = {"contents": "write", "pull_requests": "write"}
    has = {k: v for k, v in perms.items() if k != "metadata"}
    if has != asked:
        shown = ", ".join("%s=%s" % (plain(k), plain(v)) for k, v in sorted(has.items()))
        print("Note: the App's permissions are: %s." % (shown or "none"))
        print("Decision AV calls for contents=write and pull_requests=write, nothing else.")
EOF
	then
		return 0
	fi
	say "Check that the App is installed on ${repo%%/*} and that ${repo#*/} is among"
	say "the repositories selected for it."
}

status=$(api_call "$work/installation.json" "$work/auth-app" \
	"$api/repos/$repo/installation") || die "could not reach $api"
if [ "$status" = 404 ]; then
	explain_missing_installation
	die "the App is not installed on $repo (HTTP 404); no token was asked for"
fi
if [ "$status" != 200 ]; then
	show_reply "$work/installation.json"
	die "looking up the installation on $repo failed (HTTP $status)"
fi
installation=$(json_get "$work/installation.json" id) || die "no installation id in the reply"
[[ $installation =~ ^[0-9]+$ ]] || die "installation id is not a number"

# ---- 3. Ask for a token limited to this repository and two permissions --

printf '{"repositories":["%s"],"permissions":{"contents":"write","pull_requests":"write"}}' \
	"${repo#*/}" > "$work/request.json"
status=$(api_call "$work/token.json" "$work/auth-app" -X POST \
	-H "Content-Type: application/json" --data-binary "@$work/request.json" \
	"$api/app/installations/$installation/access_tokens") || die "could not reach $api"
rm -f "$work/auth-app"
if [ "$status" != 201 ]; then
	show_reply "$work/token.json"
	die "the host refused to issue a token (HTTP $status)"
fi

# ---- 4. Check what was granted before passing it on ----------------------

# The token must cover exactly this repository and nothing beyond contents
# and pull requests (the host adds read-only metadata by itself). The token
# is written to a file here and never printed by this check.
if ! python3 -I - "$work/token.json" "$repo" "$work/token" >&2 <<'EOF'
import json, re, sys

def plain(value):
    # What the host says ends up on a terminal: plain characters only.
    return re.sub(r"[^A-Za-z0-9._/:-]", "?", str(value))[:100]

try:
    doc = json.load(open(sys.argv[1]))
    if not isinstance(doc, dict):
        raise ValueError
except ValueError:
    print("  the reply is not a JSON object")
    sys.exit(1)
want_repo = sys.argv[2].lower()
allowed = {"contents": "write", "pull_requests": "write", "metadata": "read"}
problems = []
token = doc.get("token")
if not isinstance(token, str) or not re.fullmatch(r"[!-~]+", token):
    problems.append("no usable token in the reply")
    token = None
perms = doc.get("permissions")
if not isinstance(perms, dict) or not perms:
    problems.append("no permissions listed")
else:
    for name, level in perms.items():
        if allowed.get(name) != level:
            problems.append("unexpected permission %s=%s" % (plain(name), plain(level)))
# Both must hold: the host says the token is for selected repositories, and
# the one it lists is ours. A grant for "all" is refused even if only this
# repository happens to be listed today.
selection = doc.get("repository_selection")
repos = doc.get("repositories")
names = None
if isinstance(repos, list):
    names = [str(r.get("full_name", "")).lower() if isinstance(r, dict) else "?" for r in repos]
if selection != "selected" or names != [want_repo]:
    listed = "none listed" if names is None else ", ".join(plain(n) for n in names[:5])
    problems.append("token is not limited to %s (repository_selection=%s, repositories=%s)"
                    % (sys.argv[2], plain(selection), listed))
if token:
    with open(sys.argv[3], "w") as out:
        out.write(token)
for p in problems:
    print("  " + p)
sys.exit(1 if problems else 0)
EOF
then
	# Do not leave a wider token alive for an hour: revoke it.
	revoke_token || say "$not_revoked"
	die "the token grants more than was asked for; it was not passed on"
fi

token=$(cat "$work/token")
expires=$(json_get "$work/token.json" expires_at) || expires=unknown
[[ $expires =~ ^[0-9TZ:.+-]{1,40}$ ]] || expires=unknown

# ---- 5. Hand it over ------------------------------------------------------

if [ "$print_only" -eq 1 ]; then
	printf '%s\n' "$token"
else
	# --force replaces the token of the last mint. Without it sbx may
	# refuse, and the token just issued would be revoked below for nothing.
	set_args=()
	[ "$force" -eq 0 ] || set_args=(--force)
	if ! sbx secret set ${set_args[@]+"${set_args[@]}"} github --sandbox "$sandbox" -t "$token" >&2; then
		# The token was on a command line and went nowhere: do not leave it
		# alive.
		revoke_token || say "$not_revoked"
		die "sbx did not accept the token"
	fi
	say "Sandbox $sandbox can now push branches and open pull requests on $repo."
fi
say "Token of ${#token} characters, expires at $expires."
