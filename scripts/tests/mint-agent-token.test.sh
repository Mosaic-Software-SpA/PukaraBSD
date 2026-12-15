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
# Test for mint-agent-token.sh. No hardware and no network: a software
# token (SoftHSM) stands in for the hardware token, a mock on the loopback
# address stands in for the repository host and checks the signature the
# way the host would, and a fake `sbx` records what it is handed.
#
# The script's other way of using the key, a file encrypted to an OpenPGP
# key, is tested with a software OpenPGP key in a throwaway GnuPG home.
#
# The mock also plays a host that accepts the signature but has no
# installation of the App on the repository, in several forms.
#
# Not covered: a real hardware token (PIN prompt, touch), the real host,
# and the real sbx.
#
# Needs: softhsm2-util, pkcs11-tool, gpg, openssl, python3, curl.

set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
script=$here/../mint-agent-token.sh

for tool in softhsm2-util pkcs11-tool gpg gpgconf openssl python3 curl; do
	command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not installed"; exit 77; }
done
softhsm=
for p in /usr/lib/softhsm/libsofthsm2.so /usr/lib/*/softhsm/libsofthsm2.so \
	/usr/lib64/softhsm/libsofthsm2.so /usr/local/lib/softhsm/libsofthsm2.so; do
	[ -f "$p" ] && { softhsm=$p; break; }
done
[ -n "$softhsm" ] || { echo "SKIP: libsofthsm2.so not found"; exit 77; }

T=$(mktemp -d)
server=
trap '[ -z "$server" ] || kill "$server" 2>/dev/null
	gpgconf --homedir "$T/gnupg" --kill all 2>/dev/null
	gpgconf --homedir "$T/gnupg-other" --kill all 2>/dev/null
	rm -rf "$T"' EXIT
mkdir "$T/tokens" "$T/bin" "$T/tmp" "$T/home"
# Every run has a home directory whose .curlrc would add a header to each
# request. The mock notes that header, and it must never arrive.
printf 'header = "X-From-Curlrc: yes"\n' > "$T/home/.curlrc"
mkdir -m 700 "$T/gnupg" "$T/gnupg-other"

# --- a software token holding two keys: 02 is the App's, 03 is a stranger's
printf 'directories.tokendir = %s\nobjectstore.backend = file\nlog.level = ERROR\n' \
	"$T/tokens" > "$T/softhsm2.conf"
export SOFTHSM2_CONF=$T/softhsm2.conf
# put_cert TOKEN ID NAME KEYFILE: a self-signed certificate named NAME on
# key id ID. The script finds its token by this certificate.
put_cert() {
	openssl req -new -x509 -key "$4" -subj "/CN=$3" -days 30 -outform DER -out "$T/cert.der"
	pkcs11-tool --module "$softhsm" --token-label "$1" --login --pin 1234 \
		--write-object "$T/cert.der" --type cert --id "$2" >/dev/null
}
softhsm2-util --init-token --free --label test --so-pin 12345678 --pin 1234 >/dev/null
for id in 02 03; do
	openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$T/key$id.pem" 2>/dev/null
	softhsm2-util --import "$T/key$id.pem" --token test --label "key$id" --id "$id" --pin 1234 >/dev/null
	put_cert test "$id" pukarabsd-agent "$T/key$id.pem"
done
openssl pkey -in "$T/key02.pem" -pubout -out "$T/app-pub.pem"
app_fingerprint=$(openssl pkey -in "$T/key02.pem" -pubout -outform DER | openssl sha256 -binary | base64)

# --- a second token, as when the maintainer's own card is plugged in too:
# it holds somebody else's key on the same id. Both tokens also carry a
# certificate named "shared" on id 04, to test the ambiguous case.
softhsm2-util --init-token --free --label other --so-pin 12345678 --pin 1234 >/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$T/other.pem" 2>/dev/null
softhsm2-util --import "$T/other.pem" --token other --label other --id 02 --pin 1234 >/dev/null
put_cert other 02 someone-else "$T/other.pem"
put_cert other 04 shared "$T/other.pem"
put_cert test 04 shared "$T/key02.pem"

# --- the encrypted-key way: a software OpenPGP key stands in for the key on
# the maintainer's token. The App's key is encrypted to it in the form the
# host delivers ("BEGIN RSA PRIVATE KEY"). Also: a stranger's key encrypted
# the same way, and a file encrypted to a key this GnuPG home does not have.
new_pgp_key() { # new_pgp_key HOMEDIR ADDRESS
	gpg --homedir "$1" --batch --quiet --pinentry-mode loopback --passphrase '' \
		--quick-generate-key "$2" default default never 2>/dev/null
}
encrypt_to() { # encrypt_to HOMEDIR ADDRESS INPUT OUTPUT
	gpg --homedir "$1" --batch --quiet --trust-model always -r "$2" -o "$4" -e "$3"
}
new_pgp_key "$T/gnupg" maintainer@example.invalid
new_pgp_key "$T/gnupg-other" other@example.invalid
openssl pkey -in "$T/key02.pem" -traditional -out "$T/app-key.pem"
encrypt_to "$T/gnupg" maintainer@example.invalid "$T/app-key.pem" "$T/app-key.gpg"
encrypt_to "$T/gnupg" maintainer@example.invalid "$T/key03.pem" "$T/stranger-key.gpg"
encrypt_to "$T/gnupg-other" other@example.invalid "$T/app-key.pem" "$T/locked-key.gpg"

# --- fakes for sbx and gpgconf: record the arguments, do nothing else.
# sbx fails when the file sbx-fails exists, and, unless it was given
# --force, when the file sbx-has-secret exists (a sandbox that already
# holds a token). gpgconf also notes in order.log when it was called.
for name in sbx gpgconf; do
	printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/%s.log"\n' "$T" "$name" > "$T/bin/$name"
	chmod +x "$T/bin/$name"
done
printf '[ ! -e "%s/sbx-fails" ] || exit 1\n' "$T" >> "$T/bin/sbx"
printf 'case " $* " in *" --force "*) exit 0 ;; esac\n' >> "$T/bin/sbx"
printf '[ ! -e "%s/sbx-has-secret" ]\n' "$T" >> "$T/bin/sbx"
printf 'echo kill >> "%s/order.log"\n' "$T" >> "$T/bin/gpgconf"
# Three more, each switched by a file: gpgconf can be made to fail, pgrep to
# report a card daemon (one that stays alive: this test's own shell; or one
# that ends: a process that has already finished), and gpg to fail after it
# has written its output.
true &
gone_pid=$!
wait "$gone_pid"
printf '[ ! -e "%s/gpgconf-fails" ]\n' "$T" >> "$T/bin/gpgconf"
# Unless told otherwise pgrep reports one card daemon that ends when told
# to; with scdaemon-none it reports none, as the real one does, with status
# 1; with pgrep-broken it fails with status 3 and reports nothing, as the
# real one does when it cannot read the process list. With gpg-slow, gpg waits three
# seconds before it decrypts, as it would at a PIN prompt, and leaves the
# file gpg-started when the wait begins.
printf '#!/bin/sh\n[ ! -e "%s/pgrep-broken" ] || exit 3\nif [ -e "%s/scdaemon-two" ]; then echo %s; echo %s; elif [ -e "%s/scdaemon-stuck" ]; then echo %s; elif [ -e "%s/scdaemon-none" ]; then exit 1; else echo %s; fi\n' \
	"$T" "$T" "$$" "$gone_pid" "$T" "$$" "$T" "$gone_pid" > "$T/bin/pgrep"
# The agent's answer to "which card daemon is yours" is whatever the file
# scd-answer holds; without the file it has no answer. With scdaemon-two,
# pgrep reports both daemons: the one that stays and the one that ends.
printf '#!/bin/sh\n[ -e "%s/scd-answer" ] || exit 1\ncat "%s/scd-answer"\n' "$T" "$T" > "$T/bin/gpg-connect-agent"
chmod +x "$T/bin/gpg-connect-agent"
# shellcheck disable=SC2016  # the text of a script is written, not expanded
printf '#!/bin/sh\ncase " $* " in *" --decrypt "*) dec=1 ;; *) dec=0 ;; esac\nif [ $dec -eq 1 ] && [ -e "%s/gpg-slow" ]; then : > "%s/gpg-started"; sleep 3; fi\n"%s" "$@"\nrc=$?\n[ $dec -eq 0 ] || echo gpg-done >> "%s/order.log"\n[ ! -e "%s/gpg-fails-late" ] || exit 2\nexit $rc\n' \
	"$T" "$T" "$(command -v gpg)" "$T" "$T" > "$T/bin/gpg"
chmod +x "$T/bin/pgrep" "$T/bin/gpg"

# --- the mock host
cat > "$T/mock.py" <<'EOF'
import base64, json, os, subprocess, sys, tempfile, time
from http.server import BaseHTTPRequestHandler, HTTPServer

T, CLIENT = sys.argv[1], sys.argv[2]
TOKEN = "ghs_" + "x" * 516          # the long stateless form, 520 characters

def b64d(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))

# Modes in which the App has no installation covering Org/Repo: what the
# host then says about the App and about where it is installed.
def app_doc(owner="Org", perms=None):
    return {"slug": "test-agent", "owner": {"login": owner},
            "permissions": perms or {"contents": "write", "pull_requests": "write", "metadata": "read"}}
def inst(account, selection="selected", suspended=None):
    return {"account": {"login": account}, "repository_selection": selection, "suspended_at": suspended,
            "html_url": "https://github.com/organizations/%s/settings/installations/7" % account}
MISSING = {
    "not-installed":    (app_doc(), []),
    "other-repository": (app_doc(), [inst("org")]),      # the name differs in case only
    "suspended":        (app_doc(), [inst("Org", suspended="2026-01-01T00:00:00Z")]),
    "wrong-owner":      (app_doc("someone"), [inst("someone", "all")]),
    "few-permissions":  (app_doc(perms={"contents": "write", "administration": "write", "metadata": "read"}), []),
    "hostile-reply":    ({"slug": "evil\x1b[31m", "owner": {"login": "Org\x1b]0;x\x07"},
                          "permissions": {"x\x1b[2J": "y\x1b[0m"}},
                         [{"account": {"login": "Org"}, "html_url": "https://github.com/\x1b[5m"}]),
    "no-details":       None,
}

def jwt_ok(auth):
    try:
        h, c, s = auth.removeprefix("Bearer ").split(".")
        head, claims = json.loads(b64d(h)), json.loads(b64d(c))
        now = time.time()
        if head != {"alg": "RS256", "typ": "JWT"} or claims["iss"] != CLIENT:
            return False
        if not (claims["iat"] <= now < claims["exp"] <= now + 600):
            return False
        with tempfile.TemporaryDirectory(dir=T) as d:
            open(d + "/in", "w").write(h + "." + c)
            open(d + "/sig", "wb").write(b64d(s))
            return subprocess.run(["openssl", "dgst", "-sha256", "-verify", T + "/app-pub.pem",
                                   "-signature", d + "/sig", d + "/in"],
                                  capture_output=True).returncode == 0
    except Exception:
        return False

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def reply(self, code, doc=None):
        body = json.dumps(doc).encode() if doc is not None else b""
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def reply_raw(self, code, body):
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def handle_any(self):
        mode = open(T + "/mode").read().strip()
        auth = self.headers.get("Authorization", "")
        body = self.rfile.read(int(self.headers.get("Content-Length", 0) or 0))
        with open(T + "/requests.log", "a") as log:
            log.write("%s %s\n" % (self.command, self.path))
        if self.headers.get("X-From-Curlrc"):
            open(T + "/curlrc-seen", "w").close()
        if self.path == "/elsewhere":
            return self.reply(201, {"token": TOKEN})
        if self.path == "/installation/token" and self.command == "DELETE":
            return self.reply(204 if auth == "Bearer " + TOKEN else 401)
        if not jwt_ok(auth):
            return self.reply(401, {"message": "bad credentials"})
        if self.path == "/repos/Org/Repo/installation" and self.command == "GET":
            if mode in MISSING:
                return self.reply(404, {"message": "Not Found"})
            if mode == "installation-error":
                return self.reply_raw(500, b'{"message": "boom \x1b[31m at the first step"}' + b"x" * 2000)
            return self.reply(200, {"id": 4242})
        if mode in MISSING and self.command == "GET" and MISSING[mode] is not None:
            if self.path == "/app":
                return self.reply(200, MISSING[mode][0])
            if self.path == "/app/installations?per_page=100":
                return self.reply(200, MISSING[mode][1])
        if self.path == "/app/installations/4242/access_tokens" and self.command == "POST":
            want = {"repositories": ["Repo"],
                    "permissions": {"contents": "write", "pull_requests": "write"}}
            if json.loads(body) != want:
                return self.reply(422, {"message": "unexpected request body"})
            doc = {"token": TOKEN, "expires_at": "2030-01-01T00:00:00Z",
                   "permissions": {"contents": "write", "pull_requests": "write", "metadata": "read"},
                   "repository_selection": "selected", "repositories": [{"full_name": "Org/Repo"}]}
            if mode == "wide-permissions":
                doc["permissions"]["administration"] = "write"
            if mode == "all-repositories":
                doc["repository_selection"] = "all"
                del doc["repositories"]
            if mode == "all-with-list":       # "all", yet only this repository listed
                doc["repository_selection"] = "all"
            if mode == "hostile-grant":
                doc["permissions"]["evil\x1b[31m"] = "x\x1b[0m"
                doc["repository_selection"] = "sel\x1b[2J"
            if mode == "hostile-expiry":
                doc["expires_at"] = "2030\x1b[5m"
            if mode == "odd-token":
                doc["token"] = "ghs_\x1b[31mred"
            if mode == "redirect":
                self.send_response(307)
                self.send_header("Location", "/elsewhere")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            if mode == "token-error":
                return self.reply_raw(500, b'{"message": "boom \x1b[31m at the token step"}' + b"x" * 2000)
            return self.reply(201, doc)
        self.reply(404, {"message": "not found"})
    do_GET = do_POST = do_DELETE = handle_any

srv = HTTPServer(("127.0.0.1", 0), Handler)
open(T + "/port", "w").write(str(srv.server_address[1]))
srv.serve_forever()
EOF
echo ok > "$T/mode"
python3 -I "$T/mock.py" "$T" Iv23test &
server=$!
for _ in $(seq 50); do [ -s "$T/port" ] && break; sleep 0.1; done
api=http://127.0.0.1:$(cat "$T/port")

# --- a terminal for the script: pkcs11-tool only reads a PIN from one. The
# driver gives the script a pseudo-terminal as standard input and standard
# error, types the PIN each time it is asked for, and keeps standard output
# separate. It leaves the script's process ID in a file beside the output.
cat > "$T/drive.py" <<'EOF'
import os, pty, select, subprocess, sys
out_path, err_path, pin = sys.argv[1:4]
master, slave = pty.openpty()
with open(out_path, "wb") as out:
    proc = subprocess.Popen(sys.argv[4:], stdin=slave, stdout=out, stderr=slave,
                            start_new_session=True)
os.close(slave)
with open(out_path + ".pid", "w") as f:
    f.write(str(proc.pid))
seen, answered = b"", 0
with open(err_path, "wb") as err:
    while True:
        ready, _, _ = select.select([master], [], [], 0.2)
        if not ready:
            if proc.poll() is not None:
                break
            continue
        try:
            data = os.read(master, 4096)
        except OSError:
            data = b""
        if not data:
            break
        err.write(data)
        seen += data
        while seen.count(b"PIN: ") > answered:
            os.write(master, pin.encode() + b"\n")
            answered += 1
sys.exit(proc.wait())
EOF

# run ARGS...: runs the script on a pseudo-terminal; sets $rc, and leaves
# standard output in $T/out and what the terminal showed in $T/err.
run() {
	: > "$T/sbx.log"; : > "$T/requests.log"; rm -f "$T/out.pid"
	rc=0
	env PATH="$T/bin:$PATH" TMPDIR="$T/tmp" XDG_RUNTIME_DIR= GNUPGHOME="$T/gnupg" HOME="$T/home" \
		python3 -I "$T/drive.py" "$T/out" "$T/err" 1234 \
		"$script" --repo Org/Repo --module "$softhsm" --test-api "${API:-$api}" "$@" || rc=$?
}
# The host must have been asked to revoke, and must have agreed: it answers
# 204 only to the token itself.
revoked() { grep -qx 'DELETE /installation/token' "$T/requests.log" && grep -q 'Revoking the token: HTTP 204' "$T/err"; }
fails=0
check() { # check DESCRIPTION COMMAND...
	local what=$1; shift
	if "$@"; then echo "ok   $what"; else echo "FAIL $what"; fails=$((fails + 1)); sed 's/^/     | /' "$T/err"; fi
}
token="ghs_$(printf 'x%.0s' $(seq 516))"

echo ok > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a valid signature yields a token"            [ "$rc" -eq 0 ]
check "sbx receives the token for the named sandbox" grep -qx "secret set --force github --sandbox testbox -t $token" "$T/sbx.log"
check "the token is not printed"                    sh -c "! grep -q ghs_ '$T/out' '$T/err'"
check "the 520-character form is handled"           grep -q 'Token of 520 characters' "$T/err"
check "the card daemon is asked to let go"          grep -qx -- '--kill scdaemon' "$T/gpgconf.log"
check "the chosen key's fingerprint is shown"       grep -qF "SHA256:$app_fingerprint" "$T/err"

# Which token gets the PIN is decided by the certificate, never by order.
run --client-id Iv23test --sandbox testbox --cert-name someone-else
check "the token is chosen by certificate name"     sh -c "[ $rc -ne 0 ] && grep -q 'Logging in to \"other\"' '$T/err' && grep -q 'HTTP 401' '$T/err'"
run --client-id Iv23test --sandbox testbox --cert-name nobody
check "no matching token: refused"                  sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ]"
check "and no token is asked for a PIN"             sh -c "! grep -q 'Logging in' '$T/err'"
run --client-id Iv23test --sandbox testbox --key-id 04 --cert-name shared
check "two matching tokens: refused"                sh -c "[ $rc -ne 0 ] && grep -q '2 tokens hold' '$T/err' && [ ! -s '$T/requests.log' ]"
check "and no token is asked for a PIN"             sh -c "! grep -q 'Logging in' '$T/err'"
check "no working files are left behind"            sh -c "[ -z \"\$(ls -A '$T/tmp')\" ]"

run --client-id Iv23test --print
check "--print writes only the token to stdout"     sh -c "[ $rc -eq 0 ] && [ \"\$(cat '$T/out')\" = '$token' ]"
check "--print does not call sbx"                   [ ! -s "$T/sbx.log" ]

run --client-id Iv23test --sandbox testbox --key-id 03
check "a signature by another key is refused"       sh -c "[ $rc -ne 0 ] && [ ! -s '$T/sbx.log' ] && grep -q 'HTTP 401' '$T/err'"

echo wide-permissions > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a token with extra permissions is not passed on" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/sbx.log' ] && grep -q 'administration=write' '$T/err'"
check "and it is revoked"                           revoked
check "and it is not printed"                       sh -c "! grep -q ghs_ '$T/out' '$T/err'"

echo all-repositories > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a token for all repositories is not passed on" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/sbx.log' ] && grep -q 'not limited to Org/Repo' '$T/err'"
check "and it is revoked"                           revoked

echo ok > "$T/mode"
API=http://example.invalid run --client-id Iv23test --sandbox testbox
check "a non-https host is refused before signing"  sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'refusing to send' '$T/err'"
run --client-id 'a"b' --sandbox testbox
check "a malformed client id is refused"            sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ]"
run --client-id Iv23test --sandbox 'x; rm -rf /'
check "a malformed sandbox name is refused"         sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ]"
run --client-id Iv23test --sandbox --global
check "a sandbox name that looks like an option is refused" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && [ ! -s '$T/sbx.log' ]"
check "the host's address is never taken from the environment" sh -c "! grep -q 'PUKARA_GITHUB_API' '$script'"
run --client-id Iv23test
check "no sandbox and no --print is refused"        sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ]"
: > "$T/requests.log"; rc=0
env PATH="$T/bin:$PATH" TMPDIR="$T/tmp" "$script" --repo Org/Repo --test-api "$api" \
	--module "$softhsm" --client-id Iv23test --sandbox testbox < /dev/null > "$T/out" 2> "$T/err" || rc=$?
check "running without a terminal is refused"       sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'from a terminal' '$T/err'"
check "failures leave no working files behind"      sh -c "[ -z \"\$(ls -A '$T/tmp')\" ]"

# --- the encrypted-key way
echo ok > "$T/mode"
: > "$T/gpgconf.log"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "an encrypted key file yields a token"        sh -c "[ $rc -eq 0 ] && grep -qx 'secret set --force github --sandbox testbox -t $token' '$T/sbx.log'"
check "no hardware token is involved"               sh -c "! grep -q 'Logging in' '$T/err'"
check "the OpenPGP token is locked again, once"     sh -c "[ \"\$(cat '$T/gpgconf.log')\" = '--kill scdaemon' ]"
check "the key is not left on disk"                 sh -c "[ -z \"\$(ls -A '$T/tmp')\" ] && ! grep -rqs 'PRIVATE KEY' '$T/tmp' '$T/out' '$T/err'"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/stranger-key.gpg"
check "another key in the file is refused by the host" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/sbx.log' ] && grep -q 'HTTP 401' '$T/err'"
: > "$T/gpgconf.log"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/locked-key.gpg"
check "a file that cannot be decrypted: refused"    sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'could not decrypt' '$T/err'"
check "and the token is still locked again"         grep -qx -- '--kill scdaemon' "$T/gpgconf.log"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.pem"
check "a key file in the clear is refused"          sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'is not encrypted' '$T/err'"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/no-such-file"
check "a missing key file is refused"               sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'cannot read' '$T/err'"
# A key that is only stored in OpenPGP form, or that a passphrase opens,
# has no clear-text header and would be read with no token at all.
gpg --homedir "$T/gnupg" --batch --quiet -o "$T/stored-key.gpg" --store "$T/app-key.pem"
gpg --homedir "$T/gnupg" --batch --quiet -a -o "$T/stored-key.asc" --store "$T/app-key.pem"
gpg --homedir "$T/gnupg" --batch --quiet --pinentry-mode loopback --passphrase pw \
	-o "$T/passphrase-key.gpg" -c "$T/app-key.pem"
gpg --homedir "$T/gnupg" --batch --quiet --pinentry-mode loopback --passphrase pw \
	--trust-model always -r maintainer@example.invalid \
	-o "$T/key-or-passphrase.gpg" -c -e "$T/app-key.pem"
for form in stored-key.gpg stored-key.asc passphrase-key.gpg key-or-passphrase.gpg; do
	run --client-id Iv23test --sandbox testbox --encrypted-key "$T/$form"
	check "refused before anything is read: $form" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'not encrypted to an OpenPGP key alone' '$T/err' && ! grep -q Decrypting '$T/err'"
done
check "failures leave no working files behind"      sh -c "[ -z \"\$(ls -A '$T/tmp')\" ]"

# --- the host accepts the signature, but the App is not on the repository
missing() { # missing MODE: run in that mode; nothing may be asked for or handed over
	echo "$1" > "$T/mode"
	run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
	[ "$rc" -ne 0 ] && [ ! -s "$T/sbx.log" ] && ! grep -q access_tokens "$T/requests.log" &&
		grep -q 'not installed on Org/Repo' "$T/err"
}
shows() { grep -qF -- "$1" "$T/err"; }
no_escape() { ! grep -q $'\033' "$T/err"; }
check "App not installed: no token is asked for"    missing not-installed
check "and it says so"                              shows 'not installed anywhere yet'
check "and gives the link to install it"            shows 'https://github.com/apps/test-agent/installations/new'
check "and the raw reply is not what is shown"      sh -c "! grep -q '\"message\"' '$T/err'"
check "installed without this repository: refused"  missing other-repository
check "and it says so, with the page to mend it"    sh -c "grep -q 'Repo is not among' '$T/err' && grep -qF 'https://github.com/organizations/org/settings/installations/7' '$T/err'"
check "a suspended installation: refused"           missing suspended
check "and it says so"                              shows 'is suspended'
check "App owned by another account: refused"       missing wrong-owner
check "and it says whose it is and what to do"      sh -c "grep -q 'belongs to someone, not to Org' '$T/err' && grep -q 'Transfer ownership' '$T/err'"
check "an App with other permissions: refused"      missing few-permissions
check "and the difference is noted"                 shows 'administration=write, contents=write'
check "a hostile reply: refused"                    missing hostile-reply
check "and its control characters are not shown"    no_escape
check "the host says no more: still refused"        missing no-details
check "and a plain hint is given"                   shows 'Check that the App is installed on Org'
check "failures leave no working files behind"      sh -c "[ -z \"\$(ls -A '$T/tmp')\" ]"

# --- the address the credential goes to is checked whole, not by its start
for bad in "http://127.0.0.1:9@127.0.0.1:${api##*:}" "http://127.0.0.1:9@example.invalid" \
	"$api/extra" "$api.example.invalid" "https://example.invalid" \
	"https://api.github.com.example.invalid"; do
	echo ok > "$T/mode"
	API=$bad run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
	check "refused before signing: $bad" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'refusing to send' '$T/err' && ! grep -q Decrypting '$T/err'"
done

# --- the OpenPGP token is locked again, or nothing is sent
nothing_sent() { [ "$rc" -ne 0 ] && [ ! -s "$T/requests.log" ] && [ ! -s "$T/sbx.log" ]; }
: > "$T/gpgconf-fails"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
rm -f "$T/gpgconf-fails"
check "gpgconf fails: nothing is sent"              nothing_sent
check "and the person is told to unplug the token"  shows 'could not be locked again: unplug it now'
: > "$T/scdaemon-stuck"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
rm -f "$T/scdaemon-stuck"
check "the card daemon is still there: nothing is sent" nothing_sent
check "and the person is told to unplug the token"  shows 'could not be locked again: unplug it now'
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the card daemon ended when told to: the mint goes on" sh -c "[ $rc -eq 0 ] && [ -s '$T/sbx.log' ]"

# --- no card daemon in the process list. A token cannot have been unlocked
# without one, so a key that was decrypted all the same is not trusted.
: > "$T/scdaemon-none"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "decrypted with no card daemon in sight: nothing is sent" nothing_sent
check "and it says why"                             shows 'no card daemon can be found'
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/locked-key.gpg"
check "not decrypted and no card daemon: the plain reason is given" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'could not decrypt' '$T/err' && ! grep -q 'unplug' '$T/err'"
printf 'D %s\nOK\n' "$gone_pid" > "$T/scd-answer"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the agent alone names the daemon, and it ended: the mint goes on" sh -c "[ $rc -eq 0 ] && [ -s '$T/sbx.log' ]"
printf 'D %s\nOK\n' "$$" > "$T/scd-answer"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the agent alone names the daemon, and it stays: nothing is sent" nothing_sent
check "and the person is told to unplug the token"  shows 'could not be locked again: unplug it now'
rm -f "$T/scd-answer" "$T/scdaemon-none"

# --- the search for card daemons fails. That is not a search that found
# none: whether a daemon holds the PIN is not known, so nothing is sent, and
# the person is told to unplug the token even when the decryption failed.
: > "$T/pgrep-broken"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the search for card daemons fails: nothing is sent" nothing_sent
check "and the person is told to unplug the token"  shows 'could not be locked again: unplug it now'
check "and it is not taken for a key read without a token" sh -c "! grep -q 'no card daemon can be found' '$T/err'"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/locked-key.gpg"
check "not decrypted and the search fails: nothing is sent" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'could not decrypt' '$T/err'"
check "and the person is still told to unplug the token" shows 'could not be locked again: unplug it now'
check "by the exit handler as well, which tried once more" shows 'WARNING: the OpenPGP token may still be unlocked'
printf 'D %s\nOK\n' "$gone_pid" > "$T/scd-answer"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the search fails, the agent names the daemon, and it ended: the mint goes on" sh -c "[ $rc -eq 0 ] && [ -s '$T/sbx.log' ]"
printf 'D %s\nOK\n' "$$" > "$T/scd-answer"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the search fails, the agent names the daemon, and it stays: nothing is sent" nothing_sent
check "and the person is told to unplug the token"  shows 'could not be locked again: unplug it now'
rm -f "$T/scd-answer" "$T/pgrep-broken"

# --- a signal while gpg waits for the PIN. The script must not end, and
# must not lock the token, before gpg has finished; otherwise gpg would
# unlock the token after the lock.
: > "$T/gpg-slow"; : > "$T/order.log"
rm -f "$T/out.pid" "$T/gpg-started"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg" &
runner=$!
target=''
for _ in $(seq 100); do
	[ -s "$T/out.pid" ] && target=$(cat "$T/out.pid")
	[ -n "$target" ] && [ -e "$T/gpg-started" ] && break
	sleep 0.1
done
[ -z "$target" ] || kill -TERM "$target" 2>/dev/null || target=''
wait "$runner" || true
rm -f "$T/gpg-slow"
check "a signal during the PIN prompt: the script was found" [ -n "$target" ]
check "the token is locked only after gpg has finished" sh -c "[ \"\$(head -n 1 '$T/order.log')\" = gpg-done ] && grep -qx kill '$T/order.log'"
check "and nothing is sent"                         sh -c "[ ! -s '$T/requests.log' ] && [ ! -s '$T/sbx.log' ]"

# --- two GnuPG homes, each with a card daemon: only the one of the home in
# use was given the PIN, and the agent of that home says which it is
: > "$T/scdaemon-two"
printf 'D %s\nOK\n' "$gone_pid" > "$T/scd-answer"
: > "$T/sbx.log"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "another home's daemon stays, ours ended: the mint goes on" sh -c "[ $rc -eq 0 ] && [ -s '$T/sbx.log' ]"
printf 'D %s\nOK\n' "$$" > "$T/scd-answer"
: > "$T/sbx.log"; : > "$T/requests.log"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "ours is the one that stays: nothing is sent"  nothing_sent
check "and the person is told to unplug the token"  shows 'could not be locked again: unplug it now'
true &
other_gone=$!
wait "$other_gone"
printf 'D %s\nOK\n' "$other_gone" > "$T/scd-answer"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the agent names a process that is no card daemon: nothing is sent" nothing_sent
printf 'ERR 67108983 No SmartCard daemon <GPG Agent>\nD %s extra\nD\n' "$gone_pid" > "$T/scd-answer"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the agent's answer is not a process ID: nothing is sent" nothing_sent
rm -f "$T/scd-answer"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "the agent has no answer: every daemon must be gone, nothing is sent" nothing_sent
rm -f "$T/scdaemon-two"

# --- a decryption that fails counts, even after it has written the key out
: > "$T/gpg-fails-late"; : > "$T/gpgconf.log"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
rm -f "$T/gpg-fails-late"
check "gpg fails after writing the key: nothing is sent" nothing_sent
check "and it says so"                              shows 'could not decrypt'
check "and the token is locked again"               grep -qx -- '--kill scdaemon' "$T/gpgconf.log"

# --- what the host grants, and what of its words reaches the terminal
not_passed_on() { [ "$rc" -ne 0 ] && [ ! -s "$T/sbx.log" ]; }
echo all-with-list > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "\"all\" with only this repository listed: not passed on" not_passed_on
check "and it says why"                             shows 'repository_selection=all'
check "and it is revoked"                           revoked
echo ok > "$T/mode"
: > "$T/sbx-fails"
run --client-id Iv23test --sandbox testbox
rm -f "$T/sbx-fails"
check "a token that sbx refuses is not left alive"  sh -c "[ $rc -ne 0 ] && grep -q 'sbx did not accept' '$T/err'"
check "it is revoked"                               revoked
# A sandbox that still holds the token of an earlier mint.
: > "$T/sbx-has-secret"
run --client-id Iv23test --sandbox testbox
check "a token already in the sandbox is replaced"  sh -c "[ $rc -eq 0 ] && ! grep -q 'Revoking' '$T/err'"
run --client-id Iv23test --sandbox testbox --no-force
check "--no-force: sbx is not told to replace it"   grep -qx "secret set github --sandbox testbox -t $token" "$T/sbx.log"
check "--no-force: the refusal ends the mint"       sh -c "[ $rc -ne 0 ] && grep -q 'sbx did not accept' '$T/err'"
check "--no-force: the new token is revoked"        revoked
rm -f "$T/sbx-has-secret"
run --client-id Iv23test --sandbox testbox --no-force
check "--no-force into an empty sandbox works"      sh -c "[ $rc -eq 0 ] && grep -qx 'secret set github --sandbox testbox -t $token' '$T/sbx.log'"
echo redirect > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a redirect from the host is not followed"    sh -c "[ $rc -ne 0 ] && [ ! -s '$T/sbx.log' ] && ! grep -q elsewhere '$T/requests.log'"
echo hostile-grant > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a grant full of control characters: not passed on" not_passed_on
check "and they are not shown"                      no_escape
echo odd-token > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a token with control characters: not passed on" not_passed_on
check "and it is not shown"                         no_escape
echo hostile-expiry > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "an odd expiry time does not stop the mint"   sh -c "[ $rc -eq 0 ] && grep -q 'expires at unknown' '$T/err'"
check "and is not shown"                            no_escape
for step in installation-error token-error; do
	echo "$step" > "$T/mode"
	run --client-id Iv23test --sandbox testbox
	check "$step: refused, with the host's words shown" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/sbx.log' ] && grep -q 'boom' '$T/err'"
	check "but not its control characters"              no_escape
	check "and cut short"                               sh -c "! grep -q 'x\{700\}' '$T/err'"
done
check "failures leave no working files behind"      sh -c "[ -z \"\$(ls -A '$T/tmp')\" ]"

check "a .curlrc in the home directory was never read" sh -c "[ -s '$T/home/.curlrc' ] && [ ! -e '$T/curlrc-seen' ]"

if [ "$fails" -eq 0 ]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
