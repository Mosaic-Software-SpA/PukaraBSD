#!/bin/sh
# Trial R10 option 1, B2f step 1, in a maintenance boot (pkrsession.py
# --single-user --persist --in): keep the installed verification list and
# put in its place the list marked class=production (signed with the
# internal key, make-class-variants.sh's e4-class-production).
set -u
l=/etc/pukara/vexec.manifest
ls -lo $l $l.sig
cp -p $l $l.b2f-orig && cp -p $l.sig $l.sig.b2f-orig || exit 1
install -m 644 "$PKR_IN/e4-class-production" $l
install -m 644 "$PKR_IN/e4-class-production.sig" $l.sig
sed 1q $l
sync
echo "B2F-STEP1 done: $(sha256 -q $l)"
