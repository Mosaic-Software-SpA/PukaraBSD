#!/bin/sh
# Trial R10 option 1, B2f step 2, in a normal boot (pkrsession.py --persist)
# after step 1: what rc.securelevel did with the class=production list,
# then the installed list put back (it is not immutable, so root can).
set -u
l=/etc/pukara/vexec.manifest
fails=0
result() { echo "RESULT $1 $2: $3"; [ "$2" = PASS ] || fails=$((fails + 1)); }
sed 1q $l
st=$(/usr/pukara/bin/pukara-kctl vexec-status)
echo "securelevel=$(sysctl -n kern.securelevel); $st"
case $st in
mode=off*|mode=0*) result B2f.mode PASS "the list of class production was not loaded: $st" ;;
*) result B2f.mode FAIL "$st" ;;
esac
mv $l.b2f-orig $l && mv $l.sig.b2f-orig $l.sig && sed 1q $l &&
	result B2f.restore PASS "the installed list is back (takes effect at the next boot)" ||
	result B2f.restore FAIL "could not put the list back"
echo "FAILS $fails"
exit $fails
