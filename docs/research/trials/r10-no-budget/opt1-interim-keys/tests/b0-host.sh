#!/usr/bin/env bash
# Trial R10 option 1, test B0 (host): what is on disk for the internal root
# TEST key, and what a wrong passphrase does. Run from the trial worktree
# with the trial's env.sh sourced:
#   bash docs/research/trials/r10-no-budget/opt1-interim-keys/tests/b0-host.sh TRIALDIR
set -u
trial=${1:?usage: b0-host.sh TRIALDIR}
keys=$trial/build/test-keys
sig=$(command -v signify-openbsd || command -v signify)
ok=0
result() { echo "RESULT $1 $2: $3"; [ "$2" = PASS ] || ok=1; }

echo "== files of the internal root key"
ls -l "$keys"/pukara-internal-root* | awk '{print $1, $5, $NF}'
head -c 21 "$keys/pukara-internal-root.sec.age"; echo
grep -a -c '^-> scrypt ' "$keys/pukara-internal-root.sec.age" | sed 's/^/scrypt stanzas: /'
if [ "$(head -c 21 "$keys/pukara-internal-root.sec.age")" = age-encryption.org/v1 ] &&
    grep -a -q '^-> scrypt ' "$keys/pukara-internal-root.sec.age" &&
    [ ! -e "$keys/pukara-internal-root.sec" ]; then
	result B0.1 PASS "only the public key and the age file (passphrase, scrypt); no pukara-internal-root.sec"
else
	result B0.1 FAIL "unexpected files or format"
fi

echo "== clear signify secret keys anywhere under the trial and in /dev/shm"
# A signify secret key: "untrusted comment:" then base64 of "EdBK"...: RWRCSw.
# Its key number (bytes 32-39 of the decoded key: after "Ed", "BK", the
# rounds, the salt and the checksum) is the public key's (bytes 2-9).
pubnum() { sed -n 2p "$1" | base64 -d | od -An -tx1 -j2 -N8 | tr -d ' \n'; }
secnum() { sed -n 2p "$1" | base64 -d 2>/dev/null | od -An -tx1 -j32 -N8 | tr -d ' \n'; }
want=$(pubnum "$keys/pukara-internal-root.pub")
echo "internal root key number: $want"
# Positive control of the method: the alpha's TEST key pair matches itself.
if [ -f "$keys/pukara-test-release.sec" ] &&
    [ "$(pubnum "$keys/pukara-test-release.pub")" = "$(secnum "$keys/pukara-test-release.sec")" ]; then
	echo "control: pukara-test-release.sec has the key number of pukara-test-release.pub"
else
	result B0.2c FAIL "the key-number method does not match a known pair"
fi
found=
while IFS= read -r -d '' f; do
	[ "$(head -c 19 "$f" 2>/dev/null)" = "untrusted comment: " ] || continue
	line=$(sed -n 2p "$f" 2>/dev/null)
	case $line in RWRCSw*) ;; *) continue ;; esac
	num=$(secnum "$f")
	echo "secret key: $f (key number $num)"
	[ "$num" = "$want" ] && found="$found $f"
done < <(find "$trial" /dev/shm -xdev -type f -size -4k -print0 2>/dev/null)
if [ -z "$found" ]; then
	result B0.2 PASS "no clear copy of the internal root key under $trial or in /dev/shm"
else
	result B0.2 FAIL "clear copies:$found"
fi

echo "== a wrong passphrase"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "not the passphrase" >"$tmp/wrong.pass"
echo "a message" >"$tmp/msg"
python3 "$(dirname "$0")/../../../../../../scripts/alpha/typepass.py" "$tmp/wrong.pass" \
    sh -c "age -d '$keys/pukara-internal-root.sec.age' | '$sig' -S -s - -m '$tmp/msg' -x '$tmp/msg.sig'; echo \"pipeline status \$?\"" 2>&1 |
    tr -d '\r' | grep -v '^$' | sed 's/^/  /'
if [ ! -e "$tmp/msg.sig" ]; then
	result B0.3 PASS "wrong passphrase: age refuses, signify writes no signature"
else
	result B0.3 FAIL "a signature file was written ($(wc -c <"$tmp/msg.sig") bytes)"
fi
exit $ok
