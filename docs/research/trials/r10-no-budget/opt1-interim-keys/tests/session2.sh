#!/bin/sh
# Trial R10 option 1, session 2, on the image as root (pkrsession.py --in):
# A1b, A4a-e, with what a4-host.sh made on the host in $PKR_IN.
set -u
V=/usr/pukara/bin/pukara-approval-verify
# Trial fix (6 Dec): the image carries the verifier with the od fault; when the
# fixed copy is in $PKR_IN, run it (and the request maker) from there with sh.
if [ -f "$PKR_IN/fixed/pukara-approval-verify" ]; then
	V="sh $PKR_IN/fixed/pukara-approval-verify"
	R="sh $PKR_IN/fixed/pukara-approval-request"
fi
NS=pukara-approval-v1
w=/tmp/r10b
rm -rf $w && mkdir -m 700 $w && cd $w || exit 1
cp "$PKR_IN"/* .
fails=0
result() { echo "RESULT $1 $2: $3"; [ "$2" = PASS ] || fails=$((fails + 1)); }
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
keygen_says() {	# SIGNERS REQUEST: ssh-keygen's own verdict and the flags it prints
	ssh-keygen -vv -Y verify -f "$1" -I approver -n $NS -s "$2.sig" <"$2" 2>&1 |
	    sed -n 's/.*signature details: counter = \([0-9]*\), flags = \(0x[0-9a-f]*\).*/flags=\2 counter=\1/p
	        s/^\(Good "[^"]*" signature for [a-z]* with [A-Z0-9-]* key\).*/\1/p
	        s/^\(Could not verify.*\)/\1/p'
}

echo "== A1b: signed on the host by its own OpenSSH"
run A1b accepted $V a1b a1b.sig

echo "== A4: the FIDO2 stand-in, enrolled without an end date"
cp /etc/pukara/approval-signers signers-sk
printf 'approver namespaces="%s" %s\n' $NS "$(cut -d ' ' -f 1,2 sk1.pub)" >>signers-sk
cat signers-sk | cut -c 1-100
for f in 05 01 00 04; do
	says=$(keygen_says signers-sk r$f | tr '\n' ' ')
	echo "  ssh-keygen on r$f: $says"
	case $says in *'Good "pukara-approval-v1" signature'*) result A4.keygen.$f PASS "ssh-keygen: Good ($says)" ;;
	*) result A4.keygen.$f FAIL "$says" ;; esac
	case $f in
	05) run A4a accepted $V -s signers-sk r05 r05.sig
	    case $out in *class=fido2*) result A4a.class PASS "class fido2" ;; *) result A4a.class FAIL "$out" ;; esac
	    vflags=$(sed -n "s/.*nonce=$(sed -n 's/^nonce: //p' r05) .*flags=\([0-9]*\) .*/\1/p" /var/db/pukara/approval/approvals.log) ;;
	01) run A4b no-user-verification $V -s signers-sk r01 r01.sig
	    vflags=$(echo "$out" | sed -n 's/.*(flags \([0-9]*\)).*/\1/p') ;;
	00) run A4c no-user-presence $V -s signers-sk r00 r00.sig
	    vflags=$(echo "$out" | sed -n 's/.*(flags \([0-9]*\)).*/\1/p') ;;
	04) run A4c.uv-only no-user-presence $V -s signers-sk r04 r04.sig
	    vflags=$(echo "$out" | sed -n 's/.*(flags \([0-9]*\)).*/\1/p') ;;
	esac
	kflags=$(echo "$says" | sed -n 's/.*flags=0x\([0-9a-f]*\).*/\1/p')
	[ -n "$vflags" ] && [ "$(printf '%d' "0x$kflags")" = "$vflags" ] &&
		result A4e.$f PASS "verifier read flags $vflags, ssh-keygen printed 0x$kflags" ||
		result A4e.$f FAIL "verifier '$vflags', ssh-keygen '0x$kflags'"
done

echo "== A4d: after the end date"
# (1) The software line past its valid-before, the sk line valid.
sed 's/valid-before="[0-9]*Z"/valid-before="20261201Z"/' signers-sk >signers-d
run A4d.sw bad-signature $V -s signers-d d-sw d-sw.sig
ssh-keygen -Y verify -f signers-d -I approver -n $NS -s d-sw.sig <d-sw 2>&1 | sed 's/^/  ssh-keygen: /'
run A4d.sk accepted $V -s signers-d d-sk d-sk.sig
# (2) The record itself has ended (its end date moved into the past): the
# software line, no later than the end, has expired, and the FIDO2 line
# still serves (the signers file is not refused as a whole).
sed 's/^\(BN-R10-1|[^|]*|[^|]*|\)[0-9]*|/\120261201|/' /etc/pukara/exceptions >exceptions-ended
grep '^BN-R10-1|' exceptions-ended | cut -d '|' -f 1,4
run A4d.ended.sw bad-signature $V -s signers-d -x exceptions-ended e-sw e-sw.sig
run A4d.ended.sk accepted $V -s signers-d -x exceptions-ended e-sk e-sk.sig
case $out in *"class=fido2 record=-"*) result A4d.ended.record PASS "no record named once it has ended" ;;
*) result A4d.ended.record FAIL "$out" ;; esac
echo "FAILS $fails"
exit $fails
