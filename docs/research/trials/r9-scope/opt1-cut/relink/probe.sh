#!/bin/sh
# R9-M probe, run as root in the guest: the state of relinking and of
# load-time verification. Reads only. Works in single-user mode (vexec off)
# and in a normal boot that can still run dynamically linked programs.
# The relink targets are those of /etc/rc's reorder_libs (ld.so, libc,
# libcrypto) and the twelve programs that ship relink kits in base 8.0.
list=/etc/pukara/vexec.manifest
targets="/usr/libexec/ld.so /usr/lib/libc.so.104.0 /usr/lib/libcrypto.so.57.2
/usr/bin/ssh-agent /usr/libexec/smtpd-ca /usr/libexec/smtpd-control
/usr/libexec/smtpd-dispatcher /usr/libexec/smtpd-lka /usr/libexec/smtpd-queue
/usr/libexec/smtpd-scheduler /usr/libexec/sshd-auth /usr/libexec/sshd-session
/usr/sbin/httpd /usr/sbin/smtpd /usr/sbin/sshd"

echo "== date $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "== securelevel $(sysctl -n kern.securelevel)"
echo "== vexec: $(/usr/pukara/bin/pukara-kctl vexec-status 2>&1)"
echo "== kern.version:"
sysctl -n kern.version
echo "== /bsd sha256=$(sha256 -q /bsd) flags=$(ls -lo /bsd | awk '{print $5}')"
echo "== /var/db/kernel.SHA256: $(cat /var/db/kernel.SHA256 2>&1)"
listed=0
changed=0
for t in $targets; do
	want=$(sed -n "s|^SHA256 ($t) = ||p" $list)
	have=$(sha256 -q $t 2>/dev/null)
	flags=$(ls -lo $t 2>/dev/null | awk '{print $5}')
	if [ -n "$want" ] && [ "$want" = "$have" ]; then
		v=listed
		listed=$((listed + 1))
	else
		v=NOT-LISTED
		changed=$((changed + 1))
	fi
	echo "target $t $v flags=$flags sha256=$have"
done
echo "== targets: $listed with their listed hash, $changed changed"
echo "== ld.so.save: $(ls -lo /usr/libexec/ld.so.save 2>&1)"
echo "== /etc/rc.conf.local:"
cat /etc/rc.conf.local
echo "== /usr/share/relink:"
ls -lo /usr/share/relink 2>&1
if [ -d /usr/share/relink/usr ]; then
	echo "== library and program kits: $(find /usr/share/relink/usr -type f | wc -l) files"
fi
for d in /usr/share/relink/kernel/*/; do
	[ -d "$d" ] && echo "== kernel kit $d: $(ls "$d" | wc -l) entries"
done
for f in /usr/share/relink/kernel/*/relink.log; do
	[ -f "$f" ] && { echo "== $f (last lines):"; tail -15 "$f"; }
done
echo "== df:"
df -h / /tmp /usr /var 2>&1
echo "== /var/log/messages, lines about vexec, reordering, relinking, getty (last 60):"
grep -E "vexec|reorder|relink|getty" /var/log/messages 2>/dev/null | tail -60
echo "== vexec refusals in /var/log/messages, by reason:"
grep "vexec: refused" /var/log/messages 2>/dev/null |
    sed -n 's/.* uid [0-9]*: \([a-z ]*\).*/\1/p' | sort | uniq -c
echo "== vexec refusals in /var/log/messages, by file (top 15):"
grep "vexec: refused" /var/log/messages 2>/dev/null |
    sed -n 's/.*vexec: refused [a-z]* of \([^ ]*\) by.*/\1/p' | sort | uniq -c |
    sort -rn | head -15
exit 0
