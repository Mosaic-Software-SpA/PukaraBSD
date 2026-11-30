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
# never in a sandbox. It asks the hardware token that holds the App's
# private key for one signature, exchanges that for an installation token
# limited to one repository and two permissions, checks that the host
# granted no more than that, and hands the token to the sandbox proxy.
#
# The private key is never read: the token signs, after a PIN and a touch.
# What exists on this machine is a request credential that lives ten
# minutes and an access token that lives one hour. Both are kept in a
# private directory in memory-backed storage where the system has one, and
# removed on exit.
#
# Usage:
#   mint-agent-token.sh --client-id ID --sandbox NAME
#   mint-agent-token.sh --client-id ID --print      (token to standard output)
#
# Options (each also has an environment variable):
#   --client-id ID      the App's client ID             PUKARA_APP_CLIENT_ID
#   --sandbox NAME      sandbox that receives the token PUKARA_SANDBOX
#   --repo OWNER/NAME   repository to limit the token to
#                       (default Mosaic-Software-SpA/PukaraBSD)
#   --key-id HEX        PKCS#11 id of the key (default 02, which is the
#                       PIV signature slot 9c under OpenSC)
#                                                       PUKARA_PKCS11_KEY_ID
#   --module PATH       PKCS#11 module (default: OpenSC's)
#                                                       PUKARA_PKCS11_MODULE
#   --token-label TEXT  pick a token when several are present
#   --print             write the token to standard output; do not call sbx
#
# Needs: pkcs11-tool (OpenSC), curl, python3, base64, and sbx unless --print.
#
# Known weakness: `sbx secret set` takes the token as an argument, so for
# that moment other processes of the same user can read it from the process
# list. The token is limited and short-lived, which is why this is accepted.

set -euo pipefail
umask 077

die() { printf 'mint-agent-token: %s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*" >&2; }

client_id=${PUKARA_APP_CLIENT_ID:-}
sandbox=${PUKARA_SANDBOX:-}
repo=Mosaic-Software-SpA/PukaraBSD
key_id=${PUKARA_PKCS11_KEY_ID:-02}
module=${PUKARA_PKCS11_MODULE:-}
token_label=
print_only=0
# Test hook only: the test suite points this at a mock on the loopback
# address. Anything else that is not https is refused below.
api=${PUKARA_GITHUB_API:-https://api.github.com}
api_version=2026-03-10

while [ $# -gt 0 ]; do
	case "$1" in
	--client-id)   client_id=${2:?}; shift 2 ;;
	--sandbox)     sandbox=${2:?}; shift 2 ;;
	--repo)        repo=${2:?}; shift 2 ;;
	--key-id)      key_id=${2:?}; shift 2 ;;
	--module)      module=${2:?}; shift 2 ;;
	--token-label) token_label=${2:?}; shift 2 ;;
	--print)       print_only=1; shift ;;
	-h|--help)     sed -n '18,54p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
	*)             die "unknown option: $1" ;;
	esac
done

# Everything below goes into a URL, a JSON body or a command line, so each
# value is held to a strict pattern instead of being escaped.
[[ $client_id =~ ^[A-Za-z0-9._]+$ ]] || die "--client-id is missing or malformed"
[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "--repo must be OWNER/NAME"
[[ $key_id =~ ^([0-9A-Fa-f]{2})+$ ]] || die "--key-id must be hexadecimal"
if [ "$print_only" -eq 0 ]; then
	[[ $sandbox =~ ^[A-Za-z0-9._-]+$ ]] || die "--sandbox is missing or malformed (or use --print)"
fi
case "$api" in
https://*)          proto='=https' ;;
http://127.0.0.1:*) proto='=http' ;;
*)                  die "refusing to send credentials to $api" ;;
esac

need="pkcs11-tool curl python3 base64"
[ "$print_only" -eq 1 ] || need="$need sbx"
for tool in $need; do
	command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed"
done

work=$(mktemp -d "${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/mint-agent-token.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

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

# Read one value out of a JSON file. Python runs isolated (-I) and the file
# is data only.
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

# ---- 1. The request credential: a JWT signed by the hardware token -------

now=$(date +%s)
header=$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)
# Issued a minute in the past to allow for clock drift; valid nine minutes
# from now. The host accepts at most ten.
claims=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' \
	$((now - 60)) $((now + 540)) "$client_id" | b64url)
printf '%s.%s' "$header" "$claims" > "$work/signing-input"

# GnuPG's card daemon holds a token exclusively while it runs; ask it to
# let go. It starts again by itself the next time gpg needs the card.
if command -v gpgconf >/dev/null 2>&1; then
	gpgconf --kill scdaemon >/dev/null 2>&1 || true
fi

sign=(pkcs11-tool --sign --mechanism SHA256-RSA-PKCS --id "$key_id" --login
	--input-file "$work/signing-input" --output-file "$work/signature")
[ -z "$module" ] || sign+=(--module "$module")
[ -z "$token_label" ] || sign+=(--token-label "$token_label")

# pkcs11-tool reads the PIN itself, with echo turned off; this script never
# sees it. Its messages go to standard error so that --print leaves
# standard output clean, which means both of these must be the terminal.
if [ ! -t 0 ] || [ ! -t 2 ]; then
	die "run this from a terminal: the token's PIN is asked for and read there"
fi
say "Signing the request with the hardware token."
say "Enter the token's PIN when asked (it may be asked twice), then touch the token."
if ! "${sign[@]}" >&2; then
	say "Hint: is the token plugged in, and is the smartcard service running"
	say "(for example: sudo systemctl start pcscd.socket)?"
	die "the hardware token did not sign"
fi
[ -s "$work/signature" ] || die "the hardware token returned an empty signature"

{
	printf 'Authorization: Bearer %s.%s.' "$header" "$claims"
	b64url < "$work/signature"
	printf '\n'
} > "$work/auth-app"

# ---- 2. Find the installation on the repository -------------------------

status=$(api_call "$work/installation.json" "$work/auth-app" \
	"$api/repos/$repo/installation") || die "could not reach $api"
if [ "$status" != 200 ]; then
	cat "$work/installation.json" >&2 || true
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
	cat "$work/token.json" >&2 || true
	die "the host refused to issue a token (HTTP $status)"
fi

# ---- 4. Check what was granted before passing it on ----------------------

# The token must cover exactly this repository and nothing beyond contents
# and pull requests (the host adds read-only metadata by itself). The token
# is written to a file here and never printed by this check.
if ! python3 -I - "$work/token.json" "$repo" "$work/token" >&2 <<'EOF'
import json, sys
doc = json.load(open(sys.argv[1]))
want_repo = sys.argv[2].lower()
allowed = {"contents": "write", "pull_requests": "write", "metadata": "read"}
problems = []
token = doc.get("token")
if not isinstance(token, str) or not token:
    problems.append("no token in the reply")
perms = doc.get("permissions")
if not isinstance(perms, dict) or not perms:
    problems.append("no permissions listed")
else:
    for name, level in perms.items():
        if allowed.get(name) != level:
            problems.append("unexpected permission %s=%s" % (name, level))
repos = doc.get("repositories")
names = [r.get("full_name", "").lower() for r in repos] if isinstance(repos, list) else None
if names != [want_repo]:
    problems.append("token is not limited to %s (repository_selection=%s, repositories=%s)"
                    % (sys.argv[2], doc.get("repository_selection"), names))
if token:
    with open(sys.argv[3], "w") as out:
        out.write(token)
for p in problems:
    print("  " + p)
sys.exit(1 if problems else 0)
EOF
then
	# Do not leave a wider token alive for an hour: revoke it.
	if [ -s "$work/token" ]; then
		{ printf 'Authorization: Bearer '; cat "$work/token"; printf '\n'; } > "$work/auth-token"
		revoked=$(api_call /dev/null "$work/auth-token" -X DELETE "$api/installation/token") || revoked=failed
		say "Revoking the token: HTTP $revoked (204 means revoked)."
	fi
	die "the token grants more than was asked for; it was not passed on"
fi

token=$(cat "$work/token")
expires=$(json_get "$work/token.json" expires_at) || expires=unknown

# ---- 5. Hand it over ------------------------------------------------------

if [ "$print_only" -eq 1 ]; then
	printf '%s\n' "$token"
else
	sbx secret set github --sandbox "$sandbox" -t "$token" >&2 ||
		die "sbx did not accept the token"
	say "Sandbox $sandbox can now push branches and open pull requests on $repo."
fi
say "Token of ${#token} characters, expires at $expires."
