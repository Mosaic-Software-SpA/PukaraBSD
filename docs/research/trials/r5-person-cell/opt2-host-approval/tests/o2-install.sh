#!/bin/sh
# R5 option 2, install session (--persist): $PKR_IN has request.sig (the
# approval key's signature of the pending request), round (R1, R2), and for
# R1 also wrong.sig (signed with another key). Installs; effect at next boot.
. /tmp/pkr-in/in/common.sh
R=$(cat $I/round)
REQ=/etc/pukara/vexec.approved.request
$A status
if [ -f $I/wrong.sig ]; then
	got=$($A install $I/wrong.sig 2>&1); s=$?
	[ $s != 0 ] && ok "H5 a signature by another key: refused [$got]" || bad "H5 wrong key installed"
	cp $REQ /tmp/r5-req.orig
	echo "SHA256 (/usr/pukara/approved/alice/x/evil) = $(sha256 -q /bin/ksh)" >>$REQ
	got=$($A install $I/request.sig 2>&1); s=$?
	[ $s != 0 ] && ok "H5 a request changed after signing: refused [$got]" || bad "H5 changed request installed"
	cp /tmp/r5-req.orig $REQ
fi
t0=$(date +%s)
$A install $I/request.sig 2>&1 | sed 's/^/INFO: /'
echo "MEASURE: H3 $R installed in $(($(date +%s) - t0)) s"
$A status | sed 's/^/INFO: /'
cp /etc/pukara/vexec.approved /var/db/r5-$R.list && cp /etc/pukara/vexec.approved.sig /var/db/r5-$R.sig
[ -f /etc/pukara/vexec.approved ] && ok "$R installed" || bad "$R not installed"
finish o2-install-$R
