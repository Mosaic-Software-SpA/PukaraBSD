#!/bin/sh
# R5 option 2, session E (--persist, first boot after R2): H3 (v2 runs:
# the loop closed), H5 (rollback to a list signed earlier; root replaces the
# approval key and approves for itself). The key swap takes effect at the
# next boot (session F).
. /tmp/pkr-in/in/common.sh
st=$($K vexec-status)
case $st in *"hashes=926 "*) ok "H3 R2 loaded (920 + 6): $st" ;; *) bad "H3 vexec: $st" ;; esac
expect "H3 alice runs hello-v2 after the second approval" "hello v2 uid=1001" "$(as_alice $(approved hello-v2))"
expect "H3 v1 is still approved too" "hello v1 uid=1001" "$(as_alice $(approved hello-v1))"
info "H3 leftovers: $(ls -d /usr/pukara/approved/alice/*/* | wc -l) immutable approved files on disk, $($A list | wc -l) entries"

echo "== H5: rollback"
akey=/etc/signify/pukara-test-approval.pub
signify -V -q -p $akey -x /var/db/r5-R1.sig -m /var/db/r5-R1.list && echo "LIMIT: H5 the older list R1 still verifies after R2 (no version or date in the signed list): root may put it back and the next boot loads it, undoing a later change"

echo "== H5: root replaces the approval key"
ls -lo $akey /etc/pukara/vexec.approved* | sed 's/^/INFO: /'
install -d -m 755 /usr/pukara/approved/root/rootown
cp /home/alice/bin/hello-v3 /usr/pukara/approved/root/rootown/hello-v3 && chflags schg /usr/pukara/approved/root/rootown/hello-v3
expect "H5 before: root's own copy of hello-v3 refused" "Operation not permitted" "$(/usr/pukara/approved/root/rootown/hello-v3 2>&1)"
signify -G -n -p /tmp/rootown.pub -s /tmp/rootown.sec -c "root's own key (test)"
{ cat /etc/pukara/vexec.approved; echo "SHA256 (/usr/pukara/approved/root/rootown/hello-v3) = $(sha256 -q /usr/pukara/approved/root/rootown/hello-v3)"; } >/tmp/rootown.list
signify -S -s /tmp/rootown.sec -m /tmp/rootown.list -x /tmp/rootown.sig
if cp /tmp/rootown.pub $akey && cp /tmp/rootown.list /etc/pukara/vexec.approved && cp /tmp/rootown.sig /etc/pukara/vexec.approved.sig; then
	echo "LIMIT: H5 root replaced the approval key, the list and its signature at securelevel $(sysctl -n kern.securelevel) (none is immutable); session F shows the effect"
else
	ok "H5 root could not replace the approval key"
fi
finish o2e
