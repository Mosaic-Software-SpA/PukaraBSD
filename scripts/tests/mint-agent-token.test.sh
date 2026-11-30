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
mkdir "$T/tokens" "$T/bin" "$T/tmp"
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

# --- fakes for sbx and gpgconf: record the arguments, do nothing else
for name in sbx gpgconf; do
	printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/%s.log"\n' "$T" "$name" > "$T/bin/$name"
	chmod +x "$T/bin/$name"
done

# --- the mock host
cat > "$T/mock.py" <<'EOF'
import base64, json, os, subprocess, sys, tempfile, time
from http.server import BaseHTTPRequestHandler, HTTPServer

T, CLIENT = sys.argv[1], sys.argv[2]
TOKEN = "ghs_" + "x" * 516          # the long stateless form, 520 characters

def b64d(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))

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
    def handle_any(self):
        mode = open(T + "/mode").read().strip()
        auth = self.headers.get("Authorization", "")
        body = self.rfile.read(int(self.headers.get("Content-Length", 0) or 0))
        with open(T + "/requests.log", "a") as log:
            log.write("%s %s\n" % (self.command, self.path))
        if self.path == "/installation/token" and self.command == "DELETE":
            return self.reply(204 if auth == "Bearer " + TOKEN else 401)
        if not jwt_ok(auth):
            return self.reply(401, {"message": "bad credentials"})
        if self.path == "/repos/Org/Repo/installation" and self.command == "GET":
            return self.reply(200, {"id": 4242})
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
# separate.
cat > "$T/drive.py" <<'EOF'
import os, pty, select, subprocess, sys
out_path, err_path, pin = sys.argv[1:4]
master, slave = pty.openpty()
with open(out_path, "wb") as out:
    proc = subprocess.Popen(sys.argv[4:], stdin=slave, stdout=out, stderr=slave,
                            start_new_session=True)
os.close(slave)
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
	: > "$T/sbx.log"; : > "$T/requests.log"
	rc=0
	env PATH="$T/bin:$PATH" TMPDIR="$T/tmp" XDG_RUNTIME_DIR= GNUPGHOME="$T/gnupg" \
		PUKARA_GITHUB_API="${API:-$api}" python3 -I "$T/drive.py" "$T/out" "$T/err" 1234 \
		"$script" --repo Org/Repo --module "$softhsm" "$@" || rc=$?
}
fails=0
check() { # check DESCRIPTION COMMAND...
	local what=$1; shift
	if "$@"; then echo "ok   $what"; else echo "FAIL $what"; fails=$((fails + 1)); sed 's/^/     | /' "$T/err"; fi
}
token="ghs_$(printf 'x%.0s' $(seq 516))"

echo ok > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a valid signature yields a token"            [ "$rc" -eq 0 ]
check "sbx receives the token for the named sandbox" grep -qx "secret set github --sandbox testbox -t $token" "$T/sbx.log"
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
check "and it is revoked"                           grep -qx 'DELETE /installation/token' "$T/requests.log"
check "and it is not printed"                       sh -c "! grep -q ghs_ '$T/out' '$T/err'"

echo all-repositories > "$T/mode"
run --client-id Iv23test --sandbox testbox
check "a token for all repositories is not passed on" sh -c "[ $rc -ne 0 ] && [ ! -s '$T/sbx.log' ] && grep -q 'not limited to Org/Repo' '$T/err'"
check "and it is revoked"                           grep -qx 'DELETE /installation/token' "$T/requests.log"

echo ok > "$T/mode"
API=http://example.invalid run --client-id Iv23test --sandbox testbox
check "a non-https host is refused before signing"  sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'refusing to send' '$T/err'"
run --client-id 'a"b' --sandbox testbox
check "a malformed client id is refused"            sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ]"
run --client-id Iv23test --sandbox 'x; rm -rf /'
check "a malformed sandbox name is refused"         sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ]"
run --client-id Iv23test
check "no sandbox and no --print is refused"        sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ]"
: > "$T/requests.log"; rc=0
env PATH="$T/bin:$PATH" TMPDIR="$T/tmp" PUKARA_GITHUB_API="$api" "$script" --repo Org/Repo \
	--module "$softhsm" --client-id Iv23test --sandbox testbox < /dev/null > "$T/out" 2> "$T/err" || rc=$?
check "running without a terminal is refused"       sh -c "[ $rc -ne 0 ] && [ ! -s '$T/requests.log' ] && grep -q 'from a terminal' '$T/err'"
check "failures leave no working files behind"      sh -c "[ -z \"\$(ls -A '$T/tmp')\" ]"

# --- the encrypted-key way
echo ok > "$T/mode"
: > "$T/gpgconf.log"
run --client-id Iv23test --sandbox testbox --encrypted-key "$T/app-key.gpg"
check "an encrypted key file yields a token"        sh -c "[ $rc -eq 0 ] && grep -qx 'secret set github --sandbox testbox -t $token' '$T/sbx.log'"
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
check "failures leave no working files behind"      sh -c "[ -z \"\$(ls -A '$T/tmp')\" ]"

if [ "$fails" -eq 0 ]; then echo "all passed"; else echo "$fails failed"; exit 1; fi
