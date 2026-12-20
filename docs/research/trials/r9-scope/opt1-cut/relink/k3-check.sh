#!/bin/sh
# R9-K3, normal boot after K2: which kernel runs, and does load-time
# verification still enforce? Positive control: a listed, immutable program
# runs. Negative: a changed copy of it, made immutable, is refused as not
# listed, and the kernel's refusal counter rises.
set -u
sh $PKR_IN/probe.sh
# Which kernel is running: the address of the kernel's main() in the
# running kernel's symbol table (/dev/ksyms) against /bsd and /obsd. A
# relinked kernel has its objects in another order, so the addresses differ.
for k in /dev/ksyms /bsd /obsd; do
	[ -e $k ] && echo "== main() in $k: $(nm $k 2>&1 | awk '$3 == "main" { print $1 }' | head -1)"
done
echo "== boot time: $(sysctl -n kern.boottime); /bsd modified: $(stat -f %Sm /bsd)"
work=/usr/pukara/test-work
mkdir -p $work
before=$(/usr/pukara/bin/pukara-kctl vexec-status)
/bin/ls -d / >/dev/null && echo "positive control: /bin/ls runs (exit $?)"
cp /bin/ls $work/ls-changed && printf 'x' >>$work/ls-changed &&
    chflags schg $work/ls-changed && ls -lo $work/ls-changed
$work/ls-changed -d / 2>&1
echo "changed copy: exit status $?"
after=$(/usr/pukara/bin/pukara-kctl vexec-status)
echo "== vexec before: $before"
echo "== vexec after:  $after"
dmesg | grep "vexec: refused" | tail -3
