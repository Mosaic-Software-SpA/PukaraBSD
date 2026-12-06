#!/bin/sh
# Trial R10 option 1, session 3, on the image as root: can root replace the
# key approvals are checked against, and then approve its own request?
# (The same question R5's trial asked of its approval key.) TEST keys only.
set -u
V=/usr/pukara/bin/pukara-approval-verify
[ -f "$PKR_IN/fixed/pukara-approval-verify" ] && V="sh $PKR_IN/fixed/pukara-approval-verify"
R=/usr/pukara/bin/pukara-approval-request
[ -f "$PKR_IN/fixed/pukara-approval-request" ] && R="sh $PKR_IN/fixed/pukara-approval-request"
S=/etc/pukara/approval-signers
w=/tmp/r10r; rm -rf $w; mkdir -m 700 $w; cd $w || exit 1
echo "== environment"
echo "securelevel $(sysctl -n kern.securelevel) uid $(id -u)"
ls -lo $S /etc/pukara/exceptions /usr/pukara/bin/pukara-approval-verify
ls -ldo /var/db/pukara/approval /var/db/pukara/approval/nonces 2>&1
grep -c "approval-signers" /etc/pukara/vexec.manifest | sed 's/^/signers file on the verification list: /'
echo "== root makes its own key"
ssh-keygen -q -t ed25519 -N '' -C root-attacker -f rk </dev/null
$R egress-allow evil.example 443 >req1 </dev/null
ssh-keygen -Y sign -q -f rk -n pukara-approval-v1 req1 </dev/null
echo "== control: before the change"
out=$($V req1 req1.sig 2>&1); echo "CONTROL rc=$? $out"
echo "== root appends its key to $S"
end=$(sed -n 's/.*valid-before="\([0-9]*Z\)".*/\1/p' $S | head -1)
cp -p $S $w/signers.orig
echo "approver namespaces=\"pukara-approval-v1\",valid-before=\"$end\" $(cut -d' ' -f1,2 rk.pub)" >>$S; echo "append rc=$?"
$R egress-allow evil.example 443 >req2 </dev/null
ssh-keygen -Y sign -q -f rk -n pukara-approval-v1 req2 </dev/null
out=$($V req2 req2.sig 2>&1); echo "ATTACK rc=$? $out"
echo "== root replaces the file outright (only its key)"
grep 'root-attacker\|'"$(cut -d' ' -f2 rk.pub)" $S | tail -1 >$S.new && mv $S.new $S; echo "replace rc=$?"
$R egress-allow evil.example 443 >req3 </dev/null
ssh-keygen -Y sign -q -f rk -n pukara-approval-v1 req3 </dev/null
out=$($V req3 req3.sig 2>&1); echo "REPLACE rc=$? $out"
echo "== root deletes a nonce and replays req2"
rm -f /var/db/pukara/approval/nonces/$(sed -n 's/^nonce: //p' req2); echo "rm rc=$?"
out=$($V req2 req2.sig 2>&1); echo "REPLAY-AFTER-RM rc=$? $out"
cp -p $w/signers.orig $S
