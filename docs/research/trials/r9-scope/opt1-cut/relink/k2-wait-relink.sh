#!/bin/sh
# R9-K2, normal boot (enforce, securelevel 2), run with --persist: /etc/rc
# starts /usr/libexec/reorder_kernel in the background at its very end,
# after rc.securelevel raised the securelevel. Wait until it has ended
# (at most an hour), then record what it did.
set -u
log=/usr/share/relink/kernel/GENERIC.MP/relink.log
echo "== K2 at login: securelevel $(sysctl -n kern.securelevel); $(/usr/pukara/bin/pukara-kctl vexec-status)"
echo "== /bsd at login: $(sha256 -q /bsd)"
# Which kernel is running: the address of the kernel's main() in the
# running kernel's symbol table (/dev/ksyms) against /bsd and /obsd. A
# relinked kernel has its objects in another order, so the addresses differ.
for k in /dev/ksyms /bsd /obsd; do
	[ -e $k ] && echo "== main() in $k: $(nm $k 2>&1 | awk '$3 == "main" { print $1 }' | head -1)"
done
echo "== boot time: $(sysctl -n kern.boottime); /bsd modified: $(stat -f %Sm /bsd)"
i=0
while pgrep -f /usr/libexec/reorder_kernel >/dev/null && [ $i -lt 360 ]; do
	sleep 10
	i=$((i + 1))
done
echo "== reorder_kernel ended after about $((i * 10)) s of waiting (360 = still running)"
echo "== relink.log (last 30 lines):"
tail -30 $log
echo "== syslog lines of this boot about the relink:"
grep reorder_kernel /var/log/messages | tail -3
# Which kernel is running: the address of the kernel's main() in the
# running kernel's symbol table (/dev/ksyms) against /bsd and /obsd. A
# relinked kernel has its objects in another order, so the addresses differ.
for k in /dev/ksyms /bsd /obsd; do
	[ -e $k ] && echo "== main() in $k: $(nm $k 2>&1 | awk '$3 == "main" { print $1 }' | head -1)"
done
echo "== boot time: $(sysctl -n kern.boottime); /bsd modified: $(stat -f %Sm /bsd)"
sh $PKR_IN/probe.sh
