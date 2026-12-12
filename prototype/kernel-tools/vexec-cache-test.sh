#!/bin/sh
# PROTOTYPE of the PukaraBSD alpha pass. Not to be merged as it is.
#
# Tests of what load-time verification (kernel patch 0101) remembers, and
# of how it hashes a large file. Run as root outside every cell on a booted
# image at securelevel 2 with the mode "enforce". Decisions CJ and CK.
#
# The cache (CJ): a file that passed once must not pass again after its
# bytes changed. Three writers that the kernel does not see as writes to the
# file: the store of a read-only file system rewritten while it is unmounted;
# the same while it is mounted, then a reload; and a shared writable mapping
# made before the file became immutable. The first two cannot be tried any
# more: at securelevel 2 no file system that allows programs is mounted
# (decision GC), which is checked here instead. The third is checked by its
# outcome:
# EPERM, the kernel's count up by exactly one, and its log line with the
# reason. Each has its control beside it: the listed copy runs from the same
# place before the change, or an exact copy without the writer runs.
#
# Hashing (CK): a file of many pieces is hashed with the kernel lock
# released between pieces. The check here is that the hash is still right:
# the refusal of an unlisted file of zeros names its SHA-256, alone and with
# two attempts at once, while listed programs run beside them. How long
# other processes wait is a measurement, not a gate (the trial's results).
#
# It uses base tools only (makefs, vnconfig, mount) and pukara-kctl's
# try-swap and try-mapwrite. It leaves immutable files under /tmp and
# /usr/pukara/test-work, cleared only at securelevel 0.
#
#   sh vexec-cache-test.sh [path of pukara-kctl]
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

# Decision GN: nothing enters a cell with a terminal of a host session as
# descriptor 0, 1 or 2, and this test is usually started from one. It runs
# itself again without it: input from /dev/null, output into a pipe that a
# host process (cat) copies to where it went. PKR_TEST_TTY is the terminal
# the test was started from, or empty.
if [ -z "${PKR_TEST_TTY+set}" ]; then
	PKR_TEST_TTY=$(tty 2>/dev/null) || PKR_TEST_TTY=
	# Started with its input from elsewhere, the test still belongs to a
	# session, and that session's terminal is the one to hand over.
	if [ -z "$PKR_TEST_TTY" ]; then
		pkr_ctty=$(ps -o tty= -p $$ 2>/dev/null | tr -d ' ')
		case $pkr_ctty in
		'' | *\?*) ;;
		tty*) [ -c "/dev/$pkr_ctty" ] && PKR_TEST_TTY=/dev/$pkr_ctty ;;
		*) [ -c "/dev/tty$pkr_ctty" ] && PKR_TEST_TTY=/dev/tty$pkr_ctty ;;
		esac
	fi
	export PKR_TEST_TTY
	pkr_pipe=$(mktemp -u /tmp/pkr-test-pipe.XXXXXXXXXX) && mkfifo -m 600 "$pkr_pipe" ||
	    { echo "FAIL: cannot make a pipe for the test's output"; exit 2; }
	cat <"$pkr_pipe" &
	pkr_cat=$!
	sh "$0" "$@" </dev/null >"$pkr_pipe" 2>&1
	pkr_status=$?
	# A process the test left behind may still hold the pipe: cat is
	# not waited for longer than this.
	(sleep 5; kill $pkr_cat 2>/dev/null) >/dev/null 2>&1 &
	wait $pkr_cat 2>/dev/null
	rm -f "$pkr_pipe"
	exit $pkr_status
fi

K=${1:-/usr/pukara/bin/pukara-kctl}
U=20007
MB=32
failed=0
ok()  { echo "ok: $*"; }
bad() { echo "FAIL: $*"; failed=1; }
count() { $K vexec-status | sed -n 's/.*refused=\([0-9][0-9]*\).*/\1/p'; }
# log_has LINE: among the lines the kernel wrote since the mark that
# refused() sets: two refusals here have the same line.
lmark=0
log_has() { dmesg | sed -n "$((lmark + 1)),\$p" | grep -q -- "$1"; }
finish() {
	[ $failed = 0 ] && echo "vexec-cache: all checks passed" ||
	    echo "vexec-cache: SOME CHECKS FAILED"
	exit $failed
}

# refused WHAT LOGGED COMMAND...: COMMAND must fail with EPERM, the kernel's
# count must rise by exactly one, and its log must have LOGGED.
refused() {
	what=$1 logged=$2
	shift 2
	n0=$(count)
	lmark=$(dmesg | wc -l)
	out=$("$@" 2>&1)
	st=$?
	n1=$(count)
	if [ $st = 0 ]; then
		bad "$what: it ran: $out"
	elif case $out in *"Operation not permitted"*) false ;; *) true ;; esac; then
		bad "$what: not the kernel's refusal (EPERM): exit $st: $out"
	elif [ "$n1" != $((n0 + 1)) ]; then
		bad "$what: the kernel's count went from $n0 to $n1, not up by one"
	elif ! log_has "vexec: refused $logged"; then
		bad "$what: the kernel's log has no line 'vexec: refused $logged'"
	else
		ok "$what (EPERM; count $n0 to $n1; logged)"
	fi
}

# The program: a copy of /usr/bin/basename, listed by its content. With no
# argument it prints "usage: prog string [suffix]" and exits 1. The changed
# copy says "PWNED" where it said "usage": the same size, not listed.
FIND='usage: %s string'
REPL='PWNED: %s string'
# runs_listed WHAT PATH: the unchanged program must run and say "usage"
# with its own name.
runs_listed() {
	got=$("$2" 2>&1)
	case $got in
	*"usage: ${2##*/} string"*) ok "$1" ;;
	*) bad "$1: '$got'" ;;
	esac
}

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
case $($K vexec-status) in
mode=enforce*) ok "the mode is enforce" ;;
*) bad "the mode is not enforce"; finish ;;
esac
[ "$(sysctl -n kern.securelevel)" = 2 ] && ok "the securelevel is 2" ||
    bad "the securelevel is $(sysctl -n kern.securelevel), not 2"

# ---- read-only images on vnd(4) ---------------------------------------------
# An image is a regular file: root can rewrite it at securelevel 2, where no
# disk device can be opened for writing. Until decision GC this part mounted
# such images read-only, ran a listed program from one, rewrote the image
# (while unmounted; while mounted, then a reload) and saw the copy refused.
# Since GC the kernel mounts nothing at securelevel 2 without noexec, so no
# program runs from a file system that can be mounted, unmounted or rewritten
# there, and those two writers cannot reach an exec. What is checked now is
# that: the mount is refused, and with the options the program does not run
# and verification is not asked. The kernel still forgets what it remembers
# of a file system when it is unmounted or reloaded; nothing on a running
# host can show it any more (last shown by the gate run of 2026-12-11 on
# commit 8f3cd9a).
w=/tmp/vexec-cache.$$
m=/mnt/vexec-cache.$$
mkdir -p $w/a $m || { bad "cannot make $w and $m"; finish; }
cp /usr/bin/basename $w/a/prog || { bad "cp"; finish; }
chflags schg $w/a/prog
makefs -t ffs -s 8m $w/a.img $w/a >/dev/null || { bad "makefs"; finish; }
va=$(vnconfig $w/a.img) || { bad "vnconfig failed"; finish; }
mnt() { mount -r "$@" /dev/${va}a $m 2>&1 || mount -r "$@" /dev/${va}c $m 2>&1; }
ismounted() { mount | awk -v mp="$m" '$3 == mp' | grep -q .; }

lmark=$(dmesg | wc -l)
out=$(mnt)
if ismounted; then
	bad "a read-only image is mounted at securelevel 2 without noexec, nosuid and nodev: $(mount | awk -v mp="$m" '$3 == mp')"
	umount $m
else
	case $out in
	*"Operation not permitted"*)
		if dmesg | sed -n "$((lmark + 1)),\$p" |
		    grep -q "^mount: refused a new mount on $m without noexec nosuid nodev by "; then
			ok "an image whose programs could run is not mounted at securelevel 2 (EPERM; logged)"
		else
			bad "the mount of the image was refused, but the kernel's log has no line for it"
		fi ;;
	*)	bad "the mount of the image failed, but not with EPERM: $out" ;;
	esac
fi
out=$(mnt -o noexec,nosuid,nodev)
if ismounted; then
	n0=$(count)
	got=$($m/prog 2>&1)
	st=$?
	n1=$(count)
	case $st:$got in
	0:*)	bad "a program on an image mounted noexec ran: $got" ;;
	*"Permission denied"*)
		if [ "$n0" = "$n1" ]; then
			ok "mounted with noexec, nosuid and nodev, the image's program does not run (EACCES), and verification is not asked (count stays $n0)"
		else
			bad "the program on the noexec image did not run, but the kernel's count went from $n0 to $n1"
		fi ;;
	*)	bad "the program on the noexec image: exit $st: $got" ;;
	esac
	if umount $m 2>/dev/null && ! ismounted; then
		ok "a file system mounted at securelevel 2 is unmounted again"
	else
		bad "the image, mounted at securelevel 2, cannot be unmounted"
	fi
else
	bad "control: the image cannot be mounted with noexec, nosuid and nodev: $out"
fi
vnconfig -u $va
echo "untested: an image rewritten while unmounted, then mounted: no program runs from a file system mounted at securelevel 2 (decision GC)"
echo "untested: an image rewritten while mounted, then reloaded: the same; what a reload makes the kernel forget is counted at the end of this test, on a file system of the root disk"

# ---- a writable shared mapping ----------------------------------------------
# A process in a cell maps a file of its own shared and writable and closes
# the descriptor. Root then makes the file immutable: nobody has it open for
# writing, yet the mapping still writes to the pages the next exec maps. The
# kernel refuses the file while such a mapping exists. The control is an
# exact copy beside it, immutable too, that nobody mapped: it runs.
d=/usr/pukara/test-work/vexec-cache.$$
install -d -o root -g wheel -m 755 ${d%/*}
mkdir -m 755 $d || { bad "cannot make $d"; finish; }
cp /usr/bin/basename $d/prog && chown $U:$U $d/prog && chmod 755 $d/prog
cp /usr/bin/basename $d/control && chmod 755 $d/control && chflags schg $d/control
$K cell-exec $U $U $K try-mapwrite $d/prog "$FIND" "$REPL" >$w/mw.out 2>&1 &
mw=$!
i=0
while ! grep -q mapped $w/mw.out 2>/dev/null && [ $i -lt 120 ]; do
	sleep 1
	i=$((i + 1))
done
if grep -q mapped $w/mw.out; then
	chflags schg $d/prog
	runs_listed "control: an immutable exact copy that nobody mapped runs" $d/control
	refused "an immutable listed file that is mapped shared and writable is refused" \
	    "exec of $d/prog by .*: mapped for writing" $d/prog
	kill -USR1 $mw
	i=0
	while ! grep -q written $w/mw.out && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done
	if grep -q "written at" $w/mw.out; then
		refused "after a write through the mapping it is still refused" \
		    "exec of $d/prog by .*: mapped for writing" $d/prog
	else
		bad "the helper did not write through its mapping: $(tr '\n' ' ' <$w/mw.out)"
	fi
else
	bad "the helper did not map the file: $(tr '\n' ' ' <$w/mw.out)"
fi
c=$($K cell-of $mw 2>/dev/null)
kill -TERM $mw 2>/dev/null
case $c in '' | 0 | *[!0-9]*) ;; *) $K cell-kill $c >/dev/null 2>&1 ;; esac
wait $mw 2>/dev/null
# With the writer gone the file holds the changed bytes. Whatever the reason
# the kernel gives (still marked as mapped for writing, or not listed), the
# changed program must not run.
if grep -q "written at" $w/mw.out; then
	refused "with the writer gone, the changed file is still refused" \
	    "exec of $d/prog by " $d/prog
fi

# ---- what still passes --------------------------------------------------------
# Listed programs on the root disk run, again and again, and none is counted.
n0=$(count)
sh -c 'i=0; while [ $i -lt 50 ]; do /usr/bin/true || exit 1; i=$((i + 1)); done' &&
    [ "$(count)" = "$n0" ] && ok "control: 50 runs of /usr/bin/true pass, none counted" ||
    bad "/usr/bin/true is refused or counted (count $n0 to $(count))"

# ---- a file of many pieces ------------------------------------------------------
# $MB MiB of zeros, immutable and not listed: hashed in full, in 64 KiB
# pieces, before it is refused. The log must name the right hash.
big=$d/big
if dd if=/dev/zero of=$big bs=1m count=$MB 2>/dev/null && chmod 755 $big && chflags schg $big; then
	want=$(dd if=/dev/zero bs=1m count=$MB 2>/dev/null | sha256)
	refused "an unlisted file of $MB MiB is refused, and the log names its hash" \
	    "exec of $big by .*: not listed, sha256 $want" $big
	# Two attempts at once, and listed programs beside them.
	n0=$(count)
	$big >$w/a1.out 2>&1 &
	a1=$!
	$big >$w/a2.out 2>&1 &
	a2=$!
	sh -c 'i=0; while [ $i -lt 50 ]; do /usr/bin/true || exit 1; i=$((i + 1)); done' &&
	    ok "50 runs of /usr/bin/true pass beside two hashes" ||
	    bad "/usr/bin/true is refused beside two hashes"
	wait $a1 $a2
	n1=$(count)
	lines=$(dmesg | tail -n 40 | grep -c "exec of $big by .*: not listed, sha256 $want")
	if grep -q "not permitted" $w/a1.out && grep -q "not permitted" $w/a2.out &&
	    [ "$n1" = $((n0 + 2)) ] && [ "$lines" -ge 3 ]; then
		ok "two attempts at once are both refused, counted and logged with the right hash"
	else
		bad "two attempts at once: '$(cat $w/a1.out)' '$(cat $w/a2.out)'; count $n0 to $n1; $lines log lines with the right hash, 3 expected"
	fi
else
	bad "cannot make the file of $MB MiB: $(df -k $d | tail -1)"
fi

# ---- what the kernel remembers, counted ----------------------------------------
# The kernel counts the files it hashes in full (pukara-kctl vexec-hashed).
# An immutable listed program on a file system of the root disk is hashed
# once and then remembered: more runs hash nothing. A reload of its file
# system lets go of every file nobody uses, and the program is hashed
# again, and remembered again. A reload needs the file system read-only,
# and at securelevel 2 it then stays read-only until the next boot, so this
# comes last and uses /usr/obj, which nothing in the image needs. The
# program and its directory stay there, immutable.
# Another process may run a program for the first time meanwhile and be
# counted too: where no file may be hashed, one more try is made.
hashed() { $K vexec-hashed 2>/dev/null; }
o=/usr/obj/pkr-vexec-cache.$$
runs20() { i=0; while [ $i -lt 20 ]; do "$1" x >/dev/null 2>&1 || return 1; i=$((i + 1)); done; }
none_hashed() {
	a=$(hashed); runs20 $o/prog || return 1; b=$(hashed)
	[ "$a" = "$b" ] && return 0
	a=$(hashed); runs20 $o/prog || return 1; b=$(hashed)
	[ "$a" = "$b" ]
}
case $(hashed) in
'' | *[!0-9]*)
	bad "this kernel does not count the files it hashes: '$($K vexec-hashed 2>&1)'" ;;
*)
	if mkdir -m 755 $o && cp /usr/bin/basename $o/prog && cp /bin/sleep $o/sleeper &&
	    chmod 755 $o/prog $o/sleeper && chflags schg $o/prog $o/sleeper; then
		h0=$(hashed)
		runs_listed "an immutable listed copy on /usr/obj runs" $o/prog
		h1=$(hashed)
		[ "$h1" -gt "$h0" ] && ok "the kernel hashed it for that first run (files hashed: $h0 to $h1)" ||
		    bad "the first run of a new file hashed nothing (files hashed: $h0 to $h1): the count shows nothing"
		none_hashed && ok "20 more runs hash nothing: the result is remembered (files hashed: $a to $b)" ||
		    bad "20 more runs of the same file: files hashed $a to $b"
		$o/sleeper 60 &
		sl=$!
		sleep 1
		if out=$(mount -u -r /usr/obj 2>&1) && out=$(mount -u -o reload /usr/obj 2>&1); then
			h2=$(hashed)
			runs_listed "after a reload of /usr/obj the copy still runs" $o/prog
			h3=$(hashed)
			[ "$h3" -gt "$h2" ] && ok "and was hashed again: the reload made the kernel forget it (files hashed: $h2 to $h3)" ||
			    bad "after the reload the file was not hashed again (files hashed: $h2 to $h3)"
			none_hashed && ok "and is remembered again (files hashed: $a to $b)" ||
			    bad "after the reload, 20 more runs: files hashed $a to $b"
			# A program that ran across the reload is in use: say
			# whether the kernel kept what it knew of it. Either
			# is sound here, where no disk can be written under a
			# mounted file system.
			h4=$(hashed); $o/sleeper 0; h5=$(hashed)
			echo "info: a program that was running across the reload: files hashed $h4 to $h5 at its next start"
		else
			bad "/usr/obj cannot be made read-only and reloaded: $out"
		fi
		kill $sl 2>/dev/null
		wait $sl 2>/dev/null
	else
		bad "cannot make the immutable copies in $o"
	fi ;;
esac

finish
