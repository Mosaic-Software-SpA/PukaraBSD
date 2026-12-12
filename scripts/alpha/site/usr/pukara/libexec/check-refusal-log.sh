#!/bin/sh
# Gate (decision CO): the kernel's refusals are kept in /var/log/kernel, a
# file that root cannot erase or replace above securelevel 0 (the system
# append-only flag, sappnd), and /etc/syslog.conf, which sends them there,
# cannot be changed either (schg). Run as root on a booted system at
# securelevel 2 with load-time verification in "enforce".
# Prints one line per check; exits 1 if a check fails, 2 if the script
# could not do its work.
#
# Each check is by its outcome: a refusal made here must arrive in the
# file, and each way of removing it must fail and leave it there. The
# controls: a listed program runs, and the same removals work on an
# ordinary file beside the log.
#
# Not covered (plan 21): rotation at boot (decision GP; boot-test.py, step
# kernel-log-rotation, tests it across a reboot); the lines the
# kernel's rate limit leaves out in a burst; a stopped syslogd.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH

log=/var/log/kernel
conf=/etc/syslog.conf
status=0
ok()  { echo "ok: $*"; }
bad() { echo "WRONG: $*"; status=1; }

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
level=$(sysctl -n kern.securelevel)
[ "$level" -ge 1 ] 2>/dev/null || { echo "the securelevel is $level: the flags bind only above 0"; exit 2; }

flags() { ls -lo "$1" 2>/dev/null | awk '{ print $5 }'; }
case ,$(flags $log), in
*,sappnd,*) ok "$log is append-only (flags $(flags $log))" ;;
*) bad "$log is not append-only (flags '$(flags $log)')" ;;
esac
case ,$(flags $conf), in
*,schg,*) ok "$conf is immutable" ;;
*) bad "$conf is not immutable (flags '$(flags $conf)'): root could stop later lines" ;;
esac
if awk -v f=$log '$1 !~ /^#/ && $1 ~ /(^|;)kern\.debug$/ && $NF == f { found = 1 }
    END { exit !found }' $conf; then
	ok "$conf sends every kernel message to $log"
else
	bad "$conf has no line 'kern.debug $log'"
fi

# A refusal of our own: a copy of /bin/echo that is not immutable is
# refused by load-time verification, and the kernel logs its path.
install -d -o root -g wheel -m 755 /usr/pukara/test-work
d=$(mktemp -d /usr/pukara/test-work/log.XXXXXXXXXX) || exit 2
chmod 755 $d
cp /bin/echo $d/copy && chmod 755 $d/copy || exit 2
out=$(/bin/echo hi 2>&1)
[ "$out" = hi ] && ok "control: the listed /bin/echo runs" ||
    bad "control: /bin/echo does not run ('$out'), so a refusal below shows nothing"
# The kernel logs at most ten refusals a second: a quiet second first.
sleep 1
out=$($d/copy hi 2>&1)
case $out in
*"Operation not permitted"*) ok "a copy of /bin/echo that can change is refused (EPERM)" ;;
*) bad "the copy of /bin/echo was not refused by the kernel: '$out'" ;;
esac
line="vexec: refused exec of $d/copy by "
i=0
while ! grep -qF "$line" $log 2>/dev/null && [ $i -lt 60 ]; do
	sleep 1
	i=$((i + 1))
done
if grep -qF "$line" $log; then
	ok "the refusal is in $log after $i s: $(grep -F "$line" $log | tail -n 1)"
else
	bad "no line '$line' in $log after $i s"
fi

# Every way to remove the record must fail; the record must still be there.
size=$(wc -c <$log)
refused() {
	what=$1
	shift
	if out=$("$@" 2>&1); then
		bad "$what worked on $log"
	else
		case $out in
		*"Operation not permitted"*) ok "$what is refused on $log (EPERM)" ;;
		*) bad "$what failed on $log, but not with EPERM: $out" ;;
		esac
	fi
}
refused "truncating" sh -c ": >$log"
refused "overwriting in place" dd if=/dev/zero of=$log bs=1 count=16 conv=notrunc
refused "renaming" mv $log $log.gone
refused "removing" rm -f $log
refused "clearing the flag" chflags nosappnd $log
if [ -f $log ] && [ "$(wc -c <$log)" -ge "$size" ] && grep -qF "$line" $log; then
	ok "the refusal is still in $log, which did not shrink ($size bytes before)"
else
	bad "$log shrank or lost the line ($size bytes before, $(wc -c <$log 2>/dev/null) now)"
fi

# The control: the same removals work on an ordinary file beside it.
plain=$(mktemp /var/log/pkr-control.XXXXXXXXXX) || exit 2
echo "a line" >$plain
if sh -c ": >$plain" && [ ! -s $plain ] && mv $plain $plain.moved && rm -f $plain.moved &&
    [ ! -e $plain.moved ]; then
	ok "control: an ordinary file in /var/log can be truncated, renamed and removed"
else
	bad "control: an ordinary file in /var/log could not be removed, so the refusals above show nothing"
	rm -f $plain $plain.moved
fi
rm -rf $d
exit $status
