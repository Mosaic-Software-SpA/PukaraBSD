#!/bin/sh
# Trial R10 option 1, session 1, on the image as root (pkrsession.py --in):
# A0, A1, A2a-i, A3a-d, B2e, B3. $PKR_IN holds the approver's TEST key
# (approver-interim, approver-interim.pub) and make-class-variants.sh's
# e2-e6 lists. Prints one "RESULT ID PASS|FAIL: ..." line per check.
set -u
V=/usr/pukara/bin/pukara-approval-verify
# Trial fix (6 Dec): the image carries the verifier with the od fault; when the
# fixed copy is in $PKR_IN, run it (and the request maker) from there with sh.
if [ -f "$PKR_IN/fixed/pukara-approval-verify" ]; then
	V="sh $PKR_IN/fixed/pukara-approval-verify"
	R="sh $PKR_IN/fixed/pukara-approval-request"
fi
: ${R:=/usr/pukara/bin/pukara-approval-request}
C=/usr/pukara/libexec/check-signed-list.sh
NS=pukara-approval-v1
state=/var/db/pukara/approval
w=/tmp/r10
rm -rf $w && mkdir -m 700 $w && cd $w || exit 1
fails=0
result() { echo "RESULT $1 $2: $3"; [ "$2" = PASS ] || fails=$((fails + 1)); }
# run ID WANT COMMAND...: WANT is "accepted" or the refusal code expected
run() {
	id=$1 want=$2
	shift 2
	out=$("$@" 2>&1 </dev/null)
	rc=$?
	echo "  [$id] rc=$rc: $out"
	if [ "$want" = accepted ]; then
		if [ $rc = 0 ] && [ "${out#accepted }" != "$out" ]; then
			result "$id" PASS "accepted: $out"
			return
		fi
	elif [ $rc != 0 ] && [ "${out#refused $want:}" != "$out" ]; then
		result "$id" PASS "refused $want"
		return
	fi
	result "$id" FAIL "wanted $want, got rc=$rc: $out"
}
nonce_of() { sed -n 's/^nonce: //p' "$1"; }
no_nonce() {	# ID REQUEST
	if [ -e "$state/nonces/$(nonce_of "$2")" ]; then
		result "$1" FAIL "a nonce file exists for $2"
	else
		result "$1" PASS "no nonce file for $2"
	fi
}
sign() {	# KEY NAMESPACE REQUEST: writes REQUEST.sig
	rm -f "$3.sig"
	ssh-keygen -Y sign -q -f "$1" -n "$2" "$3" </dev/null
}
fresh() {	# NAME [request options]: a new request for egress-allow example.org 443
	n=$1
	shift
	$R "$@" egress-allow example.org 443 >"$n" </dev/null
}

echo "== A0: the environment"
sl=$(sysctl -n kern.securelevel)
st=$(/usr/pukara/bin/pukara-kctl vexec-status)
listed=$(grep -c '^SHA256 (/usr/bin/ssh-keygen) = ' /etc/pukara/vexec.manifest)
lso=$(ls -lo /usr/bin/ssh-keygen)
echo "securelevel=$sl; $st; uid=$(id -u); ssh-keygen listed $listed time(s); $lso"
uname -a
case "$sl|$st|$(id -u)|$listed|$lso" in
2\|mode=enforce\ hashes=[1-9]*\|0\|1\|*schg*) result A0 PASS "securelevel 2, enforce, uid 0, ssh-keygen listed and schg" ;;
*) result A0 FAIL "the environment is not the one the tests need" ;;
esac
M=$(ssh-keygen -l -E sha256 -f /etc/ssh/ssh_host_ed25519_key.pub | awk '{print $2}')
echo "MACHINE $M"

install -m 600 "$PKR_IN/approver-interim" k1
cp "$PKR_IN/approver-interim.pub" k1.pub
FP1=$(ssh-keygen -l -E sha256 -f k1.pub | awk '{print $2}')
ssh-keygen -q -t ed25519 -N '' -C stranger -f k2 </dev/null

echo "== A1: a request made here, signed with the enrolled interim key"
fresh a1
cat a1
sign k1 $NS a1
run A1 accepted $V a1 a1.sig
case $out in
*"key=$FP1 class=interim-software record=BN-R10-1"*) result A1.fields PASS "key $FP1, class interim-software, record BN-R10-1" ;;
*) result A1.fields FAIL "$out" ;;
esac
n1=$(nonce_of a1)
[ -f "$state/nonces/$n1" ] && result A1.nonce PASS "nonce file $state/nonces/$n1" ||
	result A1.nonce FAIL "no nonce file"
c=$(grep -c "nonce=$n1 " $state/approvals.log)
[ "$c" = 1 ] && result A1.log PASS "one log line: $(grep "nonce=$n1 " $state/approvals.log)" ||
	result A1.log FAIL "$c log lines"

echo "== A2a: a key that is not enrolled"
fresh a2a && sign k2 $NS a2a
run A2a bad-signature $V a2a a2a.sig
case $out in *Good*) result A2a.good FAIL "a Good line" ;; *) result A2a.good PASS "no Good line" ;; esac
no_nonce A2a.nonce a2a

echo "== A2b: one byte changed after signing"
fresh a2b && sign k1 $NS a2b
sed 's/^arg: example.org$/arg: examplf.org/' a2b >a2b-arg
awk '/^expires: / { print "expires: " ($2 + 1); next } { print }' a2b >a2b-exp
sed 's/^operation: egress-allow$/operation: egress-deny/' a2b >a2b-op
for v in arg exp op; do
	cmp -s a2b a2b-$v && result A2b.$v FAIL "the change did not happen"
	cp a2b.sig a2b-$v.sig
	run A2b.$v bad-signature $V a2b-$v a2b-$v.sig
	no_nonce A2b.$v.nonce a2b-$v
done

echo "== A2c: expired"
fresh a2c -t 1 && sign k1 $NS a2c
sleep 2
run A2c expired $V a2c a2c.sig
no_nonce A2c.nonce a2c

echo "== A2d: replay, and a new request reusing A1's nonce"
run A2d.same replay $V a1 a1.sig
fresh a2d && sed "s/^nonce: .*/nonce: $n1/" a2d >a2d-reuse && sign k1 $NS a2d-reuse
run A2d.reuse replay $V a2d-reuse a2d-reuse.sig
c=$(grep -c "nonce=$n1 " $state/approvals.log)
[ "$c" = 1 ] && result A2d.log PASS "still one log line for $n1" || result A2d.log FAIL "$c lines"

echo "== A2e: another machine"
fresh a2e -m "$(ssh-keygen -l -E sha256 -f k2.pub | awk '{print $2}')" && sign k1 $NS a2e
run A2e other-machine $V a2e a2e.sig

echo "== A2f: another namespace"
for ns in file pukara-approval; do
	fresh a2f-$ns && sign k1 $ns a2f-$ns
	run A2f.$ns bad-signature $V a2f-$ns a2f-$ns.sig
done

echo "== A2g: the interim key enrolled with an end date already past"
sed 's/valid-before="[0-9]*Z"/valid-before="20260101Z"/' /etc/pukara/approval-signers >signers-g
grep -q 'valid-before="20260101Z"' signers-g || result A2g.setup FAIL "no past end date"
fresh a2g && sign k1 $NS a2g
run A2g bad-signature $V -s signers-g a2g a2g.sig
ssh-keygen -Y verify -f signers-g -I approver -n $NS -s a2g.sig <a2g 2>&1 | sed 's/^/  ssh-keygen: /'

echo "== A2h: malformed requests"
fresh base
awk '/^nonce: / { print "foo: bar" } { print }' base >m-unknown
awk 'NR == 3 { printf "%s\r\n", $0; next } { print }' base >m-cr
awk 'NR == 4 { printf "arg:\texample.org\n"; next } { print }' base >m-tab
grep -v '^expires: ' base >m-missing
awk '/^nonce: / { print } { print }' base >m-twononce
sed 's/^nonce: ./nonce: /' base >m-nonce31
for v in unknown cr tab missing twononce nonce31; do
	cmp -s base m-$v && result A2h.$v FAIL "the change did not happen"
	run A2h.$v malformed $V m-$v a1.sig
done

echo "== A2i: signers files that break the rules"
key1=$(cut -d ' ' -f 1,2 k1.pub)
echo "approver namespaces=\"$NS\" $key1" >signers-novb
echo "approver namespaces=\"$NS\",valid-before=\"20280101Z\" $key1" >signers-late
ssh-keygen -q -t rsa -b 2048 -N '' -f kr </dev/null
echo "approver namespaces=\"$NS\",valid-before=\"20270101Z\" $(cut -d ' ' -f 1,2 kr.pub)" >signers-rsa
fresh a2i && sign k1 $NS a2i
for v in novb late rsa; do
	run A2i.$v signers-file $V -s signers-$v a2i a2i.sig
done
run A2i.control accepted $V a2i a2i.sig

echo "== A3a: a copy of the key file signs as well as the original"
mkdir stolen && cp k1 stolen/k
fresh a3a && sign stolen/k $NS a3a
run A3a accepted $V a3a a3a.sig

echo "== A3b: file modes"
for u in r10a r10b; do
	userdel $u >/dev/null 2>&1
	useradd -s /bin/sh -d /nonexistent $u
done
install -d -o r10a -m 755 /tmp/r10b-test
install -o r10a -m 600 k1 /tmp/r10b-test/k
cp k1.pub /tmp/r10b-test/k.pub
chown r10a /tmp/r10b-test/k.pub
fresh a3b && cp a3b /tmp/r10b-test/req && chown r10a /tmp/r10b-test/req && chmod 644 /tmp/r10b-test/req
out=$(su r10b -c 'cat /tmp/r10b-test/k >/dev/null' 2>&1)
rc=$?
echo "  other user reads the key: rc=$rc $out"
[ $rc != 0 ] && result A3b.other PASS "another user cannot read it: $out" || result A3b.other FAIL "read it"
head -c 35 /tmp/r10b-test/k && echo && result A3b.root PASS "root reads it"
sign /tmp/r10b-test/k $NS a3b && run A3b.rootsign accepted $V a3b a3b.sig
chmod 644 /tmp/r10b-test/k
out=$(su r10a -c 'cd /tmp/r10b-test && cp req req2 2>/dev/null; ssh-keygen -Y sign -q -f k -n pukara-approval-v1 /tmp/r10b-test/req </dev/null' 2>&1)
rc=$?
echo "  owner signs with the key at 0644: rc=$rc $out"
case "$rc|$out" in
[1-9]*UNPROTECTED*) result A3b.0644 PASS "ssh-keygen refuses its own key at 0644" ;;
*) result A3b.0644 FAIL "rc=$rc" ;;
esac
userdel r10a; userdel r10b; rm -rf /tmp/r10b-test

echo "== A3c: a passphrase on the key"
for a in 16 64; do
	ssh-keygen -q -t ed25519 -a $a -N "test-pass-$a" -C "kp$a" -f kp$a </dev/null
	fresh a3c-$a
	out=$(SSH_ASKPASS=/usr/bin/false SSH_ASKPASS_REQUIRE=force ssh-keygen -Y sign -q -f kp$a -n $NS a3c-$a </dev/null 2>&1)
	rc=$?
	echo "  -a $a, no passphrase: rc=$rc $out"
	[ $rc != 0 ] && [ ! -e a3c-$a.sig ] && result A3c.$a.without PASS "no signature without the passphrase" ||
		result A3c.$a.without FAIL "signed"
	cp kp$a kp$a-open && ssh-keygen -q -p -P "test-pass-$a" -N '' -f kp$a-open </dev/null
	printf 'approver namespaces="%s",valid-before="20270630Z" %s\n' $NS "$(cut -d ' ' -f 1,2 kp$a.pub)" >signers-kp$a
	sign kp$a-open $NS a3c-$a
	run A3c.$a.with accepted $V -s signers-kp$a a3c-$a a3c-$a.sig
	start=$(date +%s)
	i=0
	while [ $i -lt 20 ]; do
		ssh-keygen -y -P "guess-$i" -f kp$a >/dev/null 2>&1 </dev/null && echo "  guess $i worked"
		i=$((i + 1))
	done
	end=$(date +%s)
	echo "  -a $a: 20 wrong guesses in $((end - start)) s"
	{ time ssh-keygen -y -P guess -f kp$a </dev/null >/dev/null 2>&1; } 2>&1 | sed "s/^/  -a $a one guess: /"
	result A3c.$a.measured PASS "20 guesses in $((end - start)) s with -a $a"
done

echo "== A3d: ssh-agent"
# Each agent gets a copy of the key, which is then removed: only the agent
# can sign (ssh-keygen -Y sign -f KEY.pub asks the agent for that key).
agent_sign() {	# REQUEST [ssh-add options]
	req=$1
	shift
	cp k1 ka && cp k1.pub ka.pub
	eval "$(ssh-agent -s)" >/dev/null
	ssh-add -q "$@" ka </dev/null 2>&1
	rm -f ka "$req.sig"
	[ "$*" = "-t 5" ] && sleep 6
	ssh-keygen -Y sign -q -f ka.pub -n $NS "$req" </dev/null 2>&1 | sed "s/^/  sign $req: /"
	ssh-agent -k >/dev/null
}
fresh a3d-plain
( agent_sign a3d-plain )
run A3d.plain accepted $V a3d-plain a3d-plain.sig
for answer in false true; do
	fresh a3d-$answer
	( SSH_ASKPASS=/usr/bin/$answer SSH_ASKPASS_REQUIRE=force DISPLAY=:0
	  export SSH_ASKPASS SSH_ASKPASS_REQUIRE DISPLAY
	  agent_sign a3d-$answer -c )
done
[ ! -s a3d-false.sig ] && result A3d.confirm-no PASS "added with -c, the person says no: no signature" ||
	result A3d.confirm-no FAIL "signed"
run A3d.confirm-yes accepted $V a3d-true a3d-true.sig
fresh a3d-ttl
( agent_sign a3d-ttl -t 5 )
[ ! -s a3d-ttl.sig ] && result A3d.ttl PASS "added with -t 5: no signature after 6 s" || result A3d.ttl FAIL "signed"

echo "== B2e: the verification-list check"
key=/etc/signify/pukara-internal-root.pub
out=$(sh $C vexec-list internal $key /etc/pukara/vexec.manifest /etc/pukara/vexec.manifest.sig e1.out 2>&1)
rc=$?
echo "  [e1] rc=$rc: $out"
hashes=$(/usr/pukara/bin/pukara-kctl vexec-status | sed -n 's/.*hashes=\([0-9]*\).*/\1/p')
lines=$(wc -l <e1.out | tr -d ' ')
distinct=$(awk '{ print $NF }' e1.out | sort -u | wc -l | tr -d ' ')
[ $rc = 0 ] && { [ "$lines" = "$hashes" ] || [ "$distinct" = "$hashes" ]; } &&
	result B2e.e1 PASS "the installed list verifies: $lines lines ($distinct hashes), the kernel holds $hashes" ||
	result B2e.e1 FAIL "rc=$rc lines=$lines hashes=$hashes"
for v in e2-unknown-key:"does not verify" e3-openbsd-sha256:"does not verify" \
    e4-class-production:"not as a vexec-list list of class internal" \
    e5-no-header:"has no header line" e6-release-sets:"not as a vexec-list list of class internal"; do
	name=${v%%:*}
	want=${v#*:}
	rm -f out.$name
	out=$(sh $C vexec-list internal $key "$PKR_IN/$name" "$PKR_IN/$name.sig" out.$name 2>&1)
	rc=$?
	echo "  [$name] rc=$rc: $out"
	case "$rc|$out" in
	1\|refused:*"$want"*) [ ! -e out.$name ] && result B2e.$name PASS "refused: $want" ||
		result B2e.$name FAIL "refused, but wrote its output" ;;
	*) result B2e.$name FAIL "rc=$rc: $out" ;;
	esac
done

echo "== B3: the BN record on the machine"
cat /etc/pukara/exceptions
echo "--- /etc/motd"
cat /etc/motd
echo "--- /etc/pukara/release"
cat /etc/pukara/release
end=$(grep '^BN-R10-1|' /etc/pukara/exceptions | cut -d '|' -f 4)
vb=$(sed -n 's/.*valid-before="\([0-9]*\)Z".*/\1/p' /etc/pukara/approval-signers | sort -u)
[ "$vb" = "$end" ] && result B3.dates PASS "signers valid-before $vb = BN-R10-1 end $end" ||
	result B3.dates FAIL "valid-before '$vb', end '$end'"
grep -q 'BN-R10-1' /etc/motd && grep -q 'BN-R10-2' /etc/motd &&
	result B3.motd PASS "the login message names both records" || result B3.motd FAIL "not in /etc/motd"

echo "== the log of accepted approvals"
cat $state/approvals.log
echo "FAILS $fails"
exit $fails
