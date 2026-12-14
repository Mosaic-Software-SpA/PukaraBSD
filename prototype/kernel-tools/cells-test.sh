#!/bin/sh
# PROTOTYPE of the PukaraBSD alpha pass. Not to be merged as it is.
#
# Tests of the cell label of kernel patch 0101, run as root, outside every
# cell, on a booted image. Prints one line per check and exits 0 only if
# every check passed. Load-time verification may be off or on. It leaves an
# immutable set-user-ID copy of id under /usr/pukara/test-immutable (see
# below). It reads the kernel's log with dmesg, and starts a command in a
# cell some 200 times for the groups below 1000 (a minute or two under
# emulation).
#
# A check that something is refused looks at the refusal itself (the error
# the kernel gives, or the tool's own message where the tool refuses), so
# that a launcher failing for another reason does not pass it, and it has a
# positive control: the same action allowed where the rule does not apply.
# Where the control is refused too, the check shows nothing about the rule;
# it is then printed as "untested:", with the reason, and not counted.
#
#   sh cells-test.sh [path of pukara-kctl]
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
U=20007		# an unprivileged user ID, the same in every cell on purpose
# The kernel gives each cell its number (decision GB): a command started
# with cell-exec is alone in a new cell, and whatever else is in that cell
# descends from it. The test learns a cell's number from a process in it
# (cell-of). incell N: N is the number of a cell.
incell() { case $1 in '' | 0 | *[!0-9]*) return 1 ;; esac; }
failed=0 passed=0 untested=0
ok()  { echo "ok: $*"; passed=$((passed + 1)); }
bad() { echo "FAIL: $*"; failed=1; }
untested() { echo "untested: $*"; untested=$((untested + 1)); }
# yes WHAT COMMAND...: the command must succeed.
yes() { what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
# refused WHAT TEXT COMMAND...: the command must fail, saying TEXT.
refused() {
	what=$1 text=$2
	shift 2
	out=$("$@" 2>&1)
	st=$?
	if [ $st = 0 ]; then
		bad "$what: it succeeded: $out"
	else
		case $out in
		*"$text"*) ok "$what ($text)" ;;
		*) bad "$what: exit $st, not '$text': $out" ;;
		esac
	fi
}
alive() { kill -0 "$1" 2>/dev/null; }
# how_ended PID: for a child of this shell that is gone, say how it ended.
# The long-lived processes of this test only sleep: status 0 means the
# sleep ran out, 137 that something killed it.
how_ended() {
	alive "$1" && return
	wait "$1" 2>/dev/null
	echo "info: process $1 ended with status $? (0: its sleep ran out; 128 + n: signal n; 127: this shell no longer knows it)"
}

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
if [ "$($K cell-self 2>/dev/null)" = 0 ]; then
	ok "the test runs outside every cell"
else
	bad "the test does not run outside every cell, or the kernel has no cells"
	exit 1
fi

# ---- entering --------------------------------------------------------------
one=$($K cell-exec $U $U $K cell-self 2>&1)
incell "$one" && ok "a command started in a cell reports a cell ($one)" ||
    bad "a command started in a cell reports '$one'"
two=$($K cell-exec $U $U $K cell-self 2>&1)
incell "$two" && incell "$one" && [ "$two" -gt "$one" ] &&
    ok "the next command started is in a cell of its own, with a higher number ($two)" ||
    bad "the next command started in a cell reports '$two', after '$one'"
got=$($K cell-exec $U $U /bin/sh -c "$K cell-self; $K cell-self; /bin/sh -c '$K cell-self; :'; :" 2>&1)
[ "$(echo "$got" | grep -c .)" = 3 ] && incell "$(echo "$got" | sort -u)" &&
    ok "its children, and a child of a child, are in its cell ($(echo "$got" | sort -u))" ||
    bad "the children of a command in a cell report '$got'"
# Only root outside a cell is given a cell. The control is the first check.
refused "outside a cell, a user who is not root is given no cell" \
    "cannot ask for a new cell: Operation not permitted" \
    $K as-user $U $U $K cell-exec $U $U /usr/bin/true
# Rule 1. Inside a cell the tool refuses on its own, before the kernel is
# asked, and the check is of that refusal. The kernel's rule (no cell is
# given to a process in a cell) cannot be reached: only root is given one,
# and no process in a cell is root (rule 4).
got=$($K cell-exec $U $U $K cell-exec $U $U /usr/bin/true 2>&1)
case $got in
*"already in cell "[1-9]*) ok "inside a cell the tool refuses to ask for another cell (its own check, before the kernel)" ;;
*) bad "inside a cell, asking for another cell: '$got'" ;;
esac
untested "rule 1 in the kernel: only root is given a cell (rule 7), and no process in a cell is root (rule 4)"
# The tool's own refusals; the control is the first check of this file.
refused "the tool refuses user ID 0 in a cell" "uid is too small: 0" $K cell-exec 0 $U /usr/bin/true
refused "the tool refuses group ID 0 in a cell" "gid is too small: 0" $K cell-exec $U 0 /usr/bin/true
own=$($K session 2>&1)
got=$($K cell-exec $U $U $K session 2>&1)
[ -n "$got" ] && [ "$got" != "$own" ] &&
    ok "a command started in a cell has a session of its own" ||
    bad "the cell's session is '$got', the launcher's '$own'"

# ---- three cells, the same user ID -----------------------------------------
# A and B are the cells of the checks below. C is for the control of the
# cell-kill check only: if that control were ever allowed, it must not
# destroy A or B.
$K cell-exec $U $U /bin/sleep 36000 &
pa=$!
$K cell-exec $U $U /bin/sleep 36000 &
pb=$!
$K cell-exec $U $U /bin/sleep 36000 &
pc=$!
sleep 2
A=$($K cell-of $pa 2>&1) B=$($K cell-of $pb 2>&1) C=$($K cell-of $pc 2>&1)
if incell "$A" && incell "$B" && incell "$C" && [ "$A" != "$B" ] && [ "$B" != "$C" ] && [ "$A" != "$C" ]; then
	ok "the host sees which cell each process is in, and each is in its own ($A, $B, $C)"
else
	bad "cell-of reports '$A', '$B' and '$C' for three commands started in cells"
	echo "cells: SOME CHECKS FAILED (the rest needs three cells)"
	kill -9 $pa $pb $pc 2>/dev/null
	exit 1
fi

# Without a cell the same user ID may signal: this shows that what stops the
# next checks is the cell and not the ordinary rules.
yes "outside a cell, the same user may signal the process" \
    $K as-user $U $U /bin/kill -0 $pa
refused "from another cell, the same user cannot signal a process of cell $A" "No such process" \
    $K cell-exec $U $U /bin/kill -TERM $pa
alive $pa && ok "the process of cell $A is still alive" || bad "the process of cell $A died"
# The command started in the background is ended with SIGKILL, here and
# below: the output of this line is read to its end, so nothing that the
# line started may be left running.
got=$($K cell-exec $U $U /bin/sh -c '/bin/sleep 36000 & kill -0 $! && echo signalled; kill -9 $!' 2>&1)
[ "$got" = signalled ] && ok "inside a cell a process can signal a process of its own cell" ||
    bad "inside a cell, a signal to a process of the same cell: '$got'"

got=$($K cell-exec $U $U /bin/ps -axo pid 2>/dev/null | grep -cx " *$pa")
[ "$got" = 0 ] && ok "from another cell, ps does not list the process of cell $A" ||
    bad "from another cell, ps lists the process of cell $A"
got=$($K cell-exec $U $U /bin/sh -c '/bin/sleep 36000 & /bin/ps -axo pid | grep -cx " *$!"; kill -9 $!' 2>&1)
[ "$got" = 1 ] && ok "from a cell, ps lists a process of that cell" ||
    bad "from a cell, ps does not list a process of its own cell: '$got'"
got=$($K cell-exec $U $U /bin/ps -axo pid 2>/dev/null | grep -cx " *1")
[ "$got" = 0 ] && ok "from another cell, ps does not list init" ||
    bad "from another cell, ps lists init"
[ "$($K as-user $U $U $K cell-of $pa 2>&1)" = $A ] &&
    ok "outside a cell, the same user may ask the cell of the process of cell $A" ||
    bad "outside a cell, the same user cannot ask the cell of the process of cell $A"
refused "from another cell, the cell of a process of cell $A cannot be asked" "No such process" \
    $K cell-exec $U $U $K cell-of $pa
# While kern.global_ptrace is 0, OpenBSD's default, an unprivileged user may
# trace only its own descendants: the ordinary rules would then refuse both
# attaches below, and the first would show nothing about cells. Root may set
# it at any securelevel; it is 1 for these two checks only.
gp=$(sysctl -n kern.global_ptrace)
sysctl kern.global_ptrace=1 >/dev/null 2>&1 ||
    bad "kern.global_ptrace cannot be set to 1: the next two checks mean nothing"
# The process attached to is one made for this: sleep(1) ends when a
# tracer has stopped it and let it go ("nanosleep: Interrupted system
# call"), and the later checks need the process of cell $A alive. It is
# in a cell of its own.
$K cell-exec $U $U /bin/sleep 36000 &
pt=$!
sleep 1
alive $pt || bad "the process to trace, in a cell of its own, did not start"
refused "from another cell, a process of a cell cannot be traced" "attach refused: No such process" \
    $K cell-exec $U $U $K try-attach $pt
yes "outside a cell, the same user may trace it" \
    $K as-user $U $U $K try-attach $pt
kill -9 $pt 2>/dev/null
wait $pt 2>/dev/null
alive $pa && ok "the process of cell $A is alive after the trace checks" ||
    { bad "the process of cell $A did not outlive the trace checks: the checks below would mean nothing"; how_ended $pa; }
sysctl kern.global_ptrace=$gp >/dev/null 2>&1 ||
    bad "kern.global_ptrace could not be set back to '$gp'"

# ---- the host, seen from a cell --------------------------------------------
# A host process of the same user: from a cell it must not exist.
$K as-user $U $U /bin/sleep 36000 &
ph=$!
sleep 1
# What the kernel answers about that process to requests that need more
# than its existence (ptrace on a process that is not traced, a SIGIO owner,
# ktrace): from a cell every answer must be the one an unused process ID
# gets, or the answer itself shows that the process exists. The control: the
# same user outside a cell gets other answers for the process than for the
# unused ID, so the requests can tell the two apart.
# The unused ID. Once (2026-12-10, in a run of the gate on another image)
# the answers about it were those about a live process, and nothing showed
# why; 400 repetitions of this control alone did not do it again. One way
# it can happen without a fault: OpenBSD gives out process IDs at random,
# and the process that asks can be given the very ID (about once in 100,000
# times); the tool says so when it is. So, if it happens: say what is at
# that ID, and take another one. A second time fails the control, and so
# does a first time in which the asking process did not have the ID.
free=99990 tries=0 own=0
while :; do
	while kill -0 $free 2>/dev/null || [ -n "$(ps -o pid= -p $free 2>/dev/null)" ]; do free=$((free - 1)); done
	none=$($K as-user $U $U $K try-answers $free 2>&1)
	[ "$(echo "$none" | grep -vc ': No such process$')" = 0 ] && break
	tries=$((tries + 1))
	case $none in "note: $free is this process's own ID"*) own=$((own + 1)) ;; esac
	echo "info: the answers about the unused ID $free were not all 'No such process' (try $tries):" \
	    "$(echo "$none" | tr '\n' ';')"
	echo "info: at that ID now: ps '$(ps -o pid,ppid,user,stat,command -p $free 2>&1 | tail -n +2)';" \
	    "kill -0 exit $(kill -0 $free 2>/dev/null; echo $?); the host process is $ph, this shell $$"
	[ $tries -ge 2 ] && break
	free=$((free - 7))
done
# The tool's note itself, on purpose: a shell that becomes the tool asks about its own ID.
case $(/bin/sh -c "exec $K try-answers \$\$" 2>&1 | head -1) in
"note: "*" is this process's own ID") ok "control: the tool says when the ID it is asked about is its own" ;;
*) bad "control: the tool does not say when the ID it is asked about is its own" ;;
esac
if [ $tries = 1 ] && [ $own = 1 ]; then
	echo "info: the asking process had been given the unused ID itself; another ID was taken"
elif [ $tries != 0 ]; then
	bad "control: an ID that kill and ps call unused answered as a live process $tries time(s), $own of them the asking process's own ID: see the info lines"
fi
there=$($K as-user $U $U $K try-answers $ph 2>&1)
if [ -n "$there" ] && [ "$there" != "$none" ] &&
    [ "$(echo "$none" | grep -vc ': No such process$')" = 0 ]; then
	ok "control: outside a cell, the answers about a process differ from those about an unused ID"
else
	bad "control: outside a cell the answers do not tell a process from an unused ID: '$there' / '$none'"
fi
in_there=$($K cell-exec $U $U $K try-answers $ph 2>&1)
in_none=$($K cell-exec $U $U $K try-answers $free 2>&1)
if [ -n "$in_there" ] && [ "$in_there" = "$in_none" ] && [ "$in_none" = "$none" ]; then
	ok "from another cell, every answer about a host process is the answer for an unused ID ($(echo "$in_there" | grep -c .) requests)"
else
	bad "from another cell, the answers about a host process differ from those about an unused ID: '$in_there' / '$in_none'"
fi
in_other=$($K cell-exec $U $U $K try-answers $pa 2>&1)
alive $pa && [ "$in_other" = "$in_none" ] &&
    ok "from another cell, the same holds for a process of cell $A" ||
    bad "from another cell, the answers about a process of cell $A differ from those about an unused ID: '$in_other'"

# The parent. The first process of a cell has its parent outside: it is not
# told that parent's ID (0, not the ID of a host process). Inside the cell a
# child is told its parent, as anywhere. The control: outside a cell the
# same command is told a parent ID that is not 0.
got=$($K as-user $U $U /bin/sh -c 'echo $PPID; :' 2>&1)
case $got in
''|0|*[!0-9]*) bad "control: outside a cell a shell's parent ID is '$got'" ;;
*) ok "control: outside a cell a shell is told its parent's ID" ;;
esac
got=$($K cell-exec $U $U /bin/sh -c 'echo $PPID; :' 2>&1)
[ "$got" = 0 ] && ok "the first process of a cell is not told its parent's ID (0)" ||
    bad "the first process of a cell is told the parent ID '$got'"
got=$($K cell-exec $U $U /bin/sh -c 'ps -o ppid= -p $$; :' 2>&1 | tr -d ' ')
[ "$got" = 0 ] && ok "nor does the process listing give it" ||
    bad "the process listing gives the first process of a cell the parent ID '$got'"
got=$($K cell-exec $U $U /bin/sh -c 'echo $$; /bin/sh -c "echo \$PPID; :"; :' 2>&1 | tr '\n' ' ')
set -- $got
[ $# = 2 ] && [ "$1" = "$2" ] && [ "$1" != 0 ] &&
    ok "inside a cell a child is told its parent's ID" ||
    bad "inside a cell: the parent's ID and what its child is told: '$got'"
yes "outside a cell, the same user may signal its own host process" $K as-user $U $U /bin/kill -0 $ph
got=$($K cell-exec $U $U /bin/kill -0 $ph 2>&1)
case $got in
*"No such process"*) ok "from another cell, a host process does not exist for kill" ;;
*) bad "from another cell, kill of a host process says '$got'" ;;
esac
np=99998
while kill -0 $np 2>/dev/null; do np=$((np - 1)); done
got=$($K cell-exec $U $U /bin/kill -0 $np 2>&1)
case $got in
*"No such process"*) ok "the same answer as for a process that does not exist" ;;
*) bad "kill of a missing process says '$got'" ;;
esac
kt=/tmp/pukara-cells-test.kt
rm -rf $kt && mkdir -m 1777 $kt
# "No such process", the answer for an ID that is not in use: "Operation
# not permitted" would say that the process exists (decision CR).
refused "from another cell, a host process does not exist for ktrace" "No such process" \
    $K cell-exec $U $U /usr/bin/ktrace -f $kt/cell -p $ph
refused "the same answer as for a process that does not exist" "No such process" \
    $K cell-exec $U $U /usr/bin/ktrace -f $kt/cell -p $np
yes "outside a cell, the same user may ktrace it" \
    $K as-user $U $U /usr/bin/ktrace -f $kt/host -p $ph
# The host process now traces to $kt/host. A cell that asks to end all
# tracing to that file (ktrace -c -f) gets the answer it gets for a file nobody traces to,
# and the host process's trace goes on (ps shows its trace flags).
$K as-user $U $U /usr/bin/touch $kt/nobody
got=$($K cell-exec $U $U /usr/bin/ktrace -c -f $kt/host 2>&1)
st=$?
want=$($K cell-exec $U $U /usr/bin/ktrace -c -f $kt/nobody 2>&1)
stw=$?
[ "$st:$got" = "$stw:$want" ] && [ $st = 0 ] &&
    ok "from another cell, ending all tracing to a file a host process traces to says what it says for a file nobody traces to" ||
    bad "from another cell, ktrace -c -f on the host process's trace file: exit $st '$got'; on a file nobody traces to: exit $stw '$want'"
flags=$(ps -o ktrace= -p $ph | tr -d ' ')
case $flags in
'' | 0) bad "the host process is no longer traced after the cell's request (ps says '$flags')" ;;
*) ok "and the host process is still traced (ps: trace flags $flags)" ;;
esac
$K as-user $U $U /usr/bin/ktrace -c -f $kt/host -p $ph >/dev/null 2>&1
flags=$(ps -o ktrace= -p $ph | tr -d ' ')
[ "$flags" = 0 ] && ok "control: once its own user ends the trace, ps shows no trace flags" ||
    bad "control: after ktrace -c, ps still shows trace flags '$flags': the check above shows nothing"
kill $ph 2>/dev/null
rm -rf $kt

# ---- no root in a cell -----------------------------------------------------
# The kernel's own rule, apart from the tool's: the exec that enters a cell
# fails with EPERM, and the kernel logs why, while a user ID is 0 or a group
# ID is below 1000 (real, effective or saved), or a supplementary group is
# below 1000. cell-exec refuses ID 0 before the
# kernel is asked, so these checks use cell-exec-unchecked (for tests only),
# which sets exactly the IDs given. The command prints a marker, its cell
# and its IDs. The control runs it as user and group $U with no
# supplementary group; each refused run differs from the control in one ID.
# A refusal counts only if the command did not run (no marker) and the
# failure is the exec's: exit 126 and the launcher's "exec /bin/sh:
# Operation not permitted", not some other failure of the launcher.
mark=pukara-cells-test-ran.$$
probe="echo $mark cell=\$($K cell-self) uid=\$(id -u) gid=\$(id -g) groups=\$(id -G | tr ' ' ,)"
# probe_ran GOT REST: the probe ran in a cell and printed REST after it.
probe_ran() {
	c=${1#"$mark cell="}
	c=${c%% *}
	incell "$c" && [ "$1" = "$mark cell=$c $2" ]
}
got=$($K cell-exec-unchecked $U $U /bin/sh -c "$probe" 2>&1)
st=$?
[ $st = 0 ] && probe_ran "$got" "uid=$U gid=$U groups=$U" &&
    ok "the unchecked launcher starts a command in a cell as user and group $U" ||
    bad "the unchecked launcher, user and group $U: exit $st, '$got'"
refusal="126:pukara-kctl: exec /bin/sh: Operation not permitted"
kernel_refuses() {
	what=$1; shift
	got=$($K cell-exec-unchecked "$@" /bin/sh -c "$probe" 2>&1)
	st=$?
	case $st:$got in
	*$mark*) bad "$what: the command ran (exit $st): '$got'" ;;
	"$refusal") ok "$what" ;;
	*) bad "$what: not the exec's refusal (exit $st): '$got'" ;;
	esac
}
# The kernel logs each refusal, at most ten lines a second: a quiet second
# before each refusal whose line is checked keeps it from being dropped.
# quiet: that second, and a note of where the log ends. logged WHAT LINE:
# the line must be among those the kernel wrote since. Several refusals of
# this test give the same line, so one from before must not count.
quiet() {
	sleep 1
	lmark=$(dmesg | wc -l)
}
logged() {
	if dmesg | sed -n "$((lmark + 1)),\$p" | grep -q "$2"; then ok "$1"
	else bad "$1: no new line '$2'"; fi
}
said="by pukara-kctl\[[0-9]*\]"
quiet
kernel_refuses "the kernel refuses user ID 0 in a cell" 0 $U
logged "the kernel logs it" "cell: refused exec into cell [0-9]* $said uid 0: user ID 0\$"
quiet
kernel_refuses "the kernel refuses group ID 0 in a cell" $U 0
logged "the kernel logs it" "cell: refused exec into cell [0-9]* $said uid $U: group 0 is below 1000"
quiet
kernel_refuses "the kernel refuses supplementary group 0 in a cell" $U $U,0
logged "the kernel logs it" \
    "cell: refused exec into cell [0-9]* $said uid $U: supplementary group 0 is below 1000"

# ---- no privileged group in a cell -----------------------------------------
# Every group ID below 1000 is refused too, as the group (real, effective and
# saved alike) and as a supplementary group. OpenBSD's own groups are there,
# and many keep their authority in a cell although set-ID bits are ignored
# there: operator reads every disk, kmem the kernel's symbols, tty writes to
# terminals, _shadow reads the password hashes, utmp rewrites the login
# records. The rule is by number, so groups added later are covered.
# outcome GIDS: start the probe in a cell as user $U with the groups GIDS
# (cell-exec-unchecked's form: the group, then supplementary groups) and say
# what happened: "refused" (the exec's EPERM), "ran", or "other STATUS".
outcome() {
	got=$($K cell-exec-unchecked $U "$1" /bin/sh -c "$probe" 2>&1)
	st=$?
	case $st:$got in
	*$mark*) echo ran ;;
	"$refusal") echo refused ;;
	*) echo "other $st" ;;
	esac
}
n=0 primary='' supplementary=''
for e in $(awk -F: '$3 > 0 && $3 < 1000 { print $3 ":" $1 }' /etc/group); do
	g=${e%%:*} n=$((n + 1))
	o=$(outcome $g)
	[ "$o" = refused ] || primary="$primary ${e#*:}($g):$o"
	o=$(outcome $U,$U,$g)
	[ "$o" = refused ] || supplementary="$supplementary ${e#*:}($g):$o"
done
[ $n -gt 0 ] || bad "/etc/group names no group from 1 to 999"
[ -z "$primary" ] &&
    ok "the kernel refuses each of the $n groups of /etc/group from 1 to 999 as the group" ||
    bad "not refused as the group:$primary"
[ -z "$supplementary" ] &&
    ok "the kernel refuses each of them as a supplementary group" ||
    bad "not refused as a supplementary group:$supplementary"
o1=$(outcome 999) o2=$(outcome $U,$U,999)
[ "$o1:$o2" = refused:refused ] &&
    ok "group 999, which /etc/group does not name, is refused, as the group and as a supplementary group" ||
    bad "group 999: as the group $o1, as a supplementary group $o2"
# The controls: the first group allowed, and the groups of /etc/group from
# 1000 up (nogroup and nobody on OpenBSD), enter.
got=$($K cell-exec-unchecked $U 1000,1000,$U /bin/sh -c "$probe" 2>&1)
st=$?
[ $st = 0 ] && probe_ran "$got" "uid=$U gid=1000 groups=1000,$U" &&
    ok "group 1000, with supplementary groups 1000 and $U, enters a cell" ||
    bad "group 1000: exit $st, '$got'"
n=0 primary=''
for e in $(awk -F: '$3 >= 1000 { print $3 ":" $1 }' /etc/group); do
	g=${e%%:*} n=$((n + 1))
	o1=$(outcome $g) o2=$(outcome $U,$U,$g)
	[ "$o1:$o2" = ran:ran ] || primary="$primary ${e#*:}($g):$o1,$o2"
done
[ $n -gt 0 ] && [ -z "$primary" ] &&
    ok "the $n groups of /etc/group from 1000 up enter, as the group and as a supplementary group" ||
    bad "groups from 1000 up that do not enter:${primary:- none listed}"
quiet
outcome 5 >/dev/null
logged "the kernel logs the refusal of group 5 (operator)" \
    "cell: refused exec into cell [0-9]* $said uid $U: group 5 is below 1000"
quiet
outcome $U,$U,2 >/dev/null
logged "the kernel logs the refusal of supplementary group 2 (kmem)" \
    "cell: refused exec into cell [0-9]* $said uid $U: supplementary group 2 is below 1000"
# The ordinary launcher refuses only ID 0 itself; the kernel refuses the rest.
got=$($K cell-exec $U 5 /bin/sh -c "$probe" 2>&1)
st=$?
case $st:$got in
*$mark*) bad "the ordinary launcher started a command in a cell as group 5: '$got'" ;;
"$refusal") ok "the kernel refuses group 5 to the ordinary launcher too" ;;
*) bad "the ordinary launcher with group 5: not the exec's refusal (exit $st): '$got'" ;;
esac

# What four of those groups can do from inside a cell where the kernel lets
# them in. Each command prints POWER if it succeeds. Two controls show that
# the group is what grants it: outside every cell the same user with the
# group succeeds, and in a cell without the group it fails. With the group
# the kernel must refuse the entry.
root_dev=$(mount | awk '$3 == "/" { print $1 }')
raw=/dev/r${root_dev#/dev/}
raw=${raw%[a-p]}c
term=$PKR_TEST_TTY
case $term in /dev/*) ;; *) term=/dev/tty00 ;; esac
echo "info: root volume $raw: $(ls -l $raw 2>&1)"
echo "info: root's terminal: $(ls -l $term 2>&1)"
power() {
	what=$1 g=$2 cmd=$3
	got=$($K as-user $U $U,$U,$g /bin/sh -c "$cmd" 2>&1)
	case $got in
	*POWER*) ok "control: with group $g, outside a cell, a process can $what" ;;
	*) bad "control: with group $g, outside a cell, a process cannot $what, so the next two lines show nothing: '$got'" ;;
	esac
	got=$($K cell-exec-unchecked $U $U /bin/sh -c "$cmd" 2>&1)
	case $got in
	*POWER*) bad "without group $g, a process in a cell can $what: '$got'" ;;
	*) ok "without group $g, a process in a cell cannot $what" ;;
	esac
	got=$($K cell-exec-unchecked $U $U,$U,$g /bin/sh -c "$cmd" 2>&1)
	st=$?
	case $st:$got in
	*POWER*) bad "with group $g, a process in a cell can $what: '$got'" ;;
	"$refusal") ok "with group $g, nothing enters a cell to $what" ;;
	*) bad "with group $g: not the exec's refusal (exit $st): '$got'" ;;
	esac
}
power "read 1 MiB of the root volume's raw device" 5 \
    "dd if=$raw of=/dev/null bs=64k count=16 2>&1 | tail -1; dd if=$raw of=/dev/null bs=64k count=16 2>/dev/null && echo POWER"
power "read the running kernel's symbols, /dev/ksyms" 2 \
    "dd if=/dev/ksyms of=/dev/null bs=1k count=4 2>/dev/null && echo POWER"
power "read the password hashes, /etc/spwd.db" 65 \
    "dd if=/etc/spwd.db of=/dev/null bs=1k count=1 2>/dev/null && echo POWER"
# Group 4 (tty) is not among them: a terminal is its group's to write only
# while its user allows messages, and the terminal of this test does not
# ("info" above), so a check of it would show nothing.
power "rewrite the login records, /var/run/utmp" 45 "test -w /var/run/utmp && echo POWER"

# The log's rate limit: 40 refusals started at once, then one more after a quiet second, which brings the count of
# the lines left out. Each refusal is either logged or counted, and no more
# than ten lines a second are logged.
sleep 1
outcome 5 >/dev/null	# prints any count still pending from earlier
sleep 1
before=$(dmesg | wc -l)
t0=$(date +%s) pids='' i=0
while [ $i -lt 40 ]; do
	$K cell-exec-unchecked $U 5 /usr/bin/true >/dev/null 2>&1 &
	pids="$pids $!" i=$((i + 1))
done
wait $pids
t1=$(date +%s)
sleep 1
$K cell-exec-unchecked $U 5 /usr/bin/true >/dev/null 2>&1
new=$(dmesg | sed -n "$((before + 1)),\$p")
lines=$(echo "$new" | grep -c "^cell: refused exec into cell [0-9]* ")
left=$(echo "$new" | sed -n 's/^cell: \([0-9]*\) lines not logged$/\1/p' | awk '{ s += $1 } END { print s + 0 }')
secs=$((t1 - t0 + 1))
[ $((lines + left)) = 41 ] && [ $lines -le $((10 * secs + 1)) ] &&
    ok "41 refusals in $secs s: $lines lines logged, $left counted as not logged" ||
    bad "41 refusals in $secs s: $lines lines logged, $left counted as not logged"

# ---- nothing of the host goes in --------------------------------------------
# A process that has a child, or traces a process, is refused at the exec
# that enters a cell: inside, it would keep a hold on a host process. Three
# ways to hold one: a child; a child that is traced; and a process that is
# not a child and is traced (root may attach to it), which is the case the
# rule is for. The control: the same launcher by the same steps, holding
# nothing, runs the command in the cell.
got=$($K cell-exec-holding none cell $U $U $K cell-self 2>&1)
st=$?
[ $st = 0 ] && incell "$got" &&
    ok "control: the launcher of the next checks, holding nothing, runs a command in a cell ($got)" ||
    bad "control: the launcher that holds nothing: exit $st: '$got': the refusals below show nothing"
$K as-user $U $U /bin/sleep 36000 &
held=$!
sleep 1
alive $held || bad "the host process to be traced did not start"
for how in child tracee attach=$held; do
	quiet
	got=$($K cell-exec-holding $how cell $U $U $K cell-self 2>&1)
	st=$?
	case $st:$got in
	"126:pukara-kctl: exec $K: Operation not permitted")
		ok "a process that holds a host process (${how%%=*}) does not enter a cell" ;;
	*) bad "entering a cell while holding a host process (${how%%=*}): exit $st: '$got'" ;;
	esac
	logged "the kernel logs why" \
	    "cell: refused exec into cell [0-9]* $said uid $U: it has child processes, or traces a process\$"
done
kill -9 $held 2>/dev/null
wait $held 2>/dev/null

# ---- what the kernel does at the door ----------------------------------------
# Decision FS. cell-exec starts a session and closes descriptors itself;
# these launchers do not, so what the command finds is the kernel's work.
# "self" says what a process was given. Each trial has its control: the
# same launcher with "host", which asks for no cell.
field() { echo "$2" | tr ' ' '\n' | sed -n "s/^$1=//p"; }
# 1. A session: a launcher that starts none. Outside a cell the command is
# in the session and group of this shell; in the cell it leads its own,
# and the session's login name is not the host's.
got=$($K cell-exec-holding nosession host $U $U $K self 2>&1)
[ "$(field cell "$got")" = 0 ] && [ "$(field session "$got")" = other ] && [ "$(field group "$got")" = other ] &&
    [ "$(field login "$got")" != none ] &&
    ok "control: without a cell, a launcher that starts no session leaves the command in this shell's ($got)" ||
    bad "control: a launcher that starts no session, without a cell: '$got': the next check shows nothing"
got=$($K cell-exec-holding nosession cell $U $U $K self 2>&1)
incell "$(field cell "$got")" && [ "$(field session "$got")" = own ] && [ "$(field group "$got")" = own ] &&
    [ "$(field login "$got")" = none ] &&
    ok "a process that enters a cell without a session of its own is given one, with no login name ($got)" ||
    bad "entering a cell without a session: '$got'"
# The same from a session the launcher made for itself: the process keeps
# it, and the login name that session took over from this shell's is
# emptied.
got=$($K cell-exec-holding none host $U $U $K self 2>&1)
[ "$(field cell "$got")" = 0 ] && [ "$(field session "$got")" = own ] && [ "$(field login "$got")" != none ] &&
    ok "control: without a cell, the session a launcher started has this shell's login name ($got)" ||
    bad "control: a launcher that starts a session, without a cell: '$got': the next check shows nothing"
got=$($K cell-exec-holding none cell $U $U $K self 2>&1)
incell "$(field cell "$got")" && [ "$(field session "$got")" = own ] && [ "$(field login "$got")" = none ] &&
    ok "a process that enters a cell from a session of its own has no login name there ($got)" ||
    bad "entering a cell from a session the launcher started: '$got'"
# 2. A process that leads a process group cannot be given a session: it is
# refused, unless it is alone in a session of its own (cell-exec's way).
got=$($K cell-exec-holding leader host $U $U $K self 2>&1)
[ "$(field session "$got")" = other ] && [ "$(field group "$got")" = own ] &&
    ok "control: without a cell, the launcher that leads a group in this shell's session runs the command ($got)" ||
    bad "control: the launcher that leads a group, without a cell: '$got': the next check shows nothing"
quiet
got=$($K cell-exec-holding leader cell $U $U $K self 2>&1)
st=$?
[ "$st:$got" = "126:pukara-kctl: exec $K: Operation not permitted" ] &&
    ok "a process that leads a process group in a session of the host does not enter a cell" ||
    bad "entering a cell as the leader of a group in a host session: exit $st: '$got'"
logged "the kernel logs why" \
    "cell: refused exec into cell [0-9]* $said uid $U: it leads a process group, or a session it is not alone in\$"
# 3. Descriptors: /dev/null as 5, and event queues that watch this shell
# as 6 and as 0.
got=$($K cell-exec-holding fds host $U $U $K self 2>&1)
[ "$(field fds "$got")" = 0,1,2,5,6 ] &&
    ok "control: without a cell, descriptors 5, 6 and an event queue as 0 stay open across exec ($got)" ||
    bad "control: the launcher that keeps descriptors, without a cell: '$got': the next check shows nothing"
got=$($K cell-exec-holding fds cell $U $U $K self 2>&1)
incell "$(field cell "$got")" && [ "$(field fds "$got")" = 1,2 ] &&
    ok "at entry the kernel closes descriptors from 3 up, and an event queue among 0 to 2 ($got)" ||
    bad "entering a cell with descriptors 5, 6 and an event queue as 0: '$got'"
# 4. A socket as descriptor 0 whose SIGIO goes to this shell.
got=$($K cell-exec-holding sigio host $U $U $K self 2>&1)
[ "$(field owner0 "$got")" = set ] &&
    ok "control: without a cell, the socket's owner for SIGIO stays across exec ($got)" ||
    bad "control: the launcher that sets an owner for SIGIO, without a cell: '$got': the next check shows nothing"
got=$($K cell-exec-holding sigio cell $U $U $K self 2>&1)
incell "$(field cell "$got")" && [ "$(field owner0 "$got")" = none ] && [ "$(field fds "$got")" = 0,1,2 ] &&
    ok "at entry the kernel clears a socket's owner for SIGIO and keeps the socket ($got)" ||
    bad "entering a cell with a socket whose SIGIO goes to a host process: '$got'"
# 4a. A session that controls a terminal which is not among descriptors 0
# to 2: decision GN's test of those descriptors finds nothing, and the
# session test refuses the process, since a session with a terminal is not
# "alone". (Found by reading the cell model against the kernel on
# 2026-12-13: the model had let this one in. Its check X5-tty-sess.)
got=$($K cell-exec-holding ctty host $U $U $K self 2>&1)
# The two sides of the new terminal are two descriptors above 2; which
# two is the C library's business (4 and 5 on OpenBSD 8.0).
pkr_above=$(field fds "$got" | tr ',' '\n' | awk '$1 > 2 { n++ } END { print n + 0 }')
[ "$(field cell "$got")" = 0 ] && [ "$(field session "$got")" = own ] && [ "$(field ctty "$got")" = yes ] &&
    [ "$pkr_above" = 2 ] && case $(field fds "$got") in 0,1,2,*) true ;; *) false ;; esac &&
    ok "control: without a cell, the launcher whose session controls a new terminal, kept as two descriptors above 2, runs the command ($got)" ||
    bad "control: the launcher whose session controls a terminal, without a cell: '$got': the next check shows nothing"
quiet
got=$($K cell-exec-holding ctty cell $U $U $K self 2>&1)
st=$?
[ "$st:$got" = "126:pukara-kctl: exec $K: Operation not permitted" ] &&
    ok "a process whose session controls a terminal does not enter a cell, though the terminal is none of descriptors 0 to 2" ||
    bad "entering a cell as the leader of a session that controls a terminal: exit $st: '$got'"
logged "the kernel logs why" \
    "cell: refused exec into cell [0-9]* $said uid $U: it leads a process group, or a session it is not alone in\$"
# 4b. A terminal of a host session (decision GN). The test was started from
# one ($PKR_TEST_TTY) and runs without it; here it is handed over on
# purpose. The control keeps the same terminal across an exec that enters
# no cell.
tty_refusal="126:pukara-kctl: exec $K: Operation not permitted"
case $PKR_TEST_TTY in
/dev/*)
	got=$($K as-user $U $U $K self <$PKR_TEST_TTY 2>&1)
	[ "$(field cell "$got")" = 0 ] && [ "$(field fds "$got")" = 0,1,2 ] &&
	    ok "control: without a cell, a process keeps the terminal of the test's session as descriptor 0 ($got)" ||
	    bad "control: a process that keeps the terminal as descriptor 0, without a cell: '$got': the next checks show nothing"
	quiet
	got=$($K cell-exec $U $U $K self <$PKR_TEST_TTY 2>&1)
	[ "$?:$got" = "$tty_refusal" ] &&
	    ok "with the terminal of a host session as descriptor 0, nothing enters a cell ($got)" ||
	    bad "entering a cell with the test's terminal as descriptor 0: '$got'"
	logged "the kernel logs it" \
	    "cell: refused exec into cell [0-9]* $said uid $U: a terminal that a session controls is its descriptor 0\$"
	quiet
	$K cell-exec $U $U $K self >$PKR_TEST_TTY 2>/dev/null
	[ $? = 126 ] &&
	    ok "nor with it as descriptor 1 (exit 126)" ||
	    bad "entering a cell with the test's terminal as descriptor 1 did not fail with 126"
	logged "the kernel logs it" \
	    "cell: refused exec into cell [0-9]* $said uid $U: a terminal that a session controls is its descriptor 1\$"
	;;
*)	untested "a terminal of a host session as descriptor 0 or 1: the test's session has no terminal" ;;
esac
# /dev/console is no terminal of its own: at each use it stands for the
# terminal the console is on, or the one its output was turned to. It
# never passes, whatever it stands for now.
got=$($K as-user $U $U $K self </dev/console 2>&1)
[ "$(field cell "$got")" = 0 ] && [ "$(field fds "$got")" = 0,1,2 ] &&
    ok "control: without a cell, a process keeps /dev/console as descriptor 0 ($got)" ||
    bad "control: a process that keeps /dev/console as descriptor 0, without a cell: '$got': the next check shows nothing"
quiet
got=$($K cell-exec $U $U $K self </dev/console 2>&1)
[ "$?:$got" = "$tty_refusal" ] &&
    ok "with /dev/console as descriptor 0, nothing enters a cell ($got)" ||
    bad "entering a cell with /dev/console as descriptor 0: '$got'"
logged "the kernel logs it" \
    "cell: refused exec into cell [0-9]* $said uid $U: the console is its descriptor 0\$"
# The display's control device is marked as a terminal and is none; its
# driver must not be asked for one (the kernel would stop). It is no
# terminal of a session, so the process enters.
if [ -c /dev/ttyCcfg ] && (: </dev/ttyCcfg) 2>/dev/null; then
	got=$($K cell-exec $U $U $K self </dev/ttyCcfg 2>&1)
	incell "$(field cell "$got")" &&
	    ok "with the display's control device as descriptor 0 a process enters, and the kernel runs on ($got)" ||
	    bad "entering a cell with the display's control device as descriptor 0: '$got'"
else
	untested "the display's control device as descriptor 0: this machine has none that opens"
fi
# A terminal of the cell's own: the launcher makes a new pseudo-terminal,
# which no session controls, and relays it; inside, the cell's first
# process takes it as its controlling terminal. The shell in the cell says
# which terminal it has, which one controls it, and its cell.
got=$($K cell-exec -t $U $U /bin/sh -c 'echo "tty=$(tty) ctty=$(ps -o tty= -p $$ | tr -d " ") cell=$('"$K"' cell-self)"' </dev/null 2>&1 | tr -d '\r')
# The line may come after others that the terminal relayed.
got=$(echo "$got" | grep 'tty=/dev/' | tail -n 1)
t=${got#*tty=/dev/}; t=${t%% *}
c=${got#* ctty=}; c=${c%% *}
n=${got#* cell=}; n=${n%% *}
case $t in
ttyp*) incell "$n" && { [ "$c" = "$t" ] || [ "tty$c" = "$t" ]; } &&
	    ok "given a new terminal that no session controls, a process enters and makes it the controlling terminal of its session ($got)" ||
	    bad "a cell with a terminal of its own: '$got'" ;;
*)	bad "a cell with a terminal of its own: '$got'" ;;
esac
case ${PKR_TEST_TTY#/dev/} in
"$t") bad "the cell's terminal is the test's own ($t)" ;;
*) ok "that terminal ($t) is not the one the test was started from (${PKR_TEST_TTY:-none})" ;;
esac
untested "a session that takes the terminal while the exec that enters sleeps (the kernel looks again and kills the process): a test cannot hit that window on purpose"
# 5. A trace on a host process (decision GE). The launcher sets a trace,
# which children inherit, on a host shell, and waits. The shell then starts
# a child, which inherits the trace. Then the launcher goes on. Without a
# cell the shell and its child stay traced; as the launcher enters a cell
# the kernel ends both traces. In both runs a trace that another process
# set, on a third host process, stays: the kernel ends the launcher's own.
# The same with "ktracefd" (decision GL): a helper of the launcher sets the
# trace and ends, and the launcher keeps the trace file as descriptor 0.
# The kernel ends every trace into a file the process keeps.
traced() {
	case $(ps -o ktrace= -p "$1" 2>/dev/null | tr -d ' ') in
	'' | 0) return 1 ;;
	esac
}
yn() { "$@" && echo yes || echo no; }
ge=/tmp/pukara-cells-test.ge
rm -rf $ge
# trace_trial ktrace|ktracefd cell|host: prints what was seen, one word a fact.
trace_trial() {
	d=$ge/$1.$2
	mkdir -p $d
	sh -c "while [ ! -e $d/go ]; do sleep 1; done; sleep 300 & echo \$! > $d/kid; wait" >/dev/null 2>&1 &
	th=$!
	sleep 300 >/dev/null 2>&1 &
	to=$!
	ktrace -f $d/other.out -p $to
	$K cell-exec-holding "$1=$th:$d/trace.out:$d/enter" $2 $U $U $K cell-self >$d/launch.out 2>&1 &
	tl=$!
	i=0
	while ! traced $th && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done
	set=$(yn traced $th)
	touch $d/go
	i=0
	while [ ! -s $d/kid ] && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done
	tk=$(cat $d/kid 2>/dev/null)
	inherited=$(yn traced "${tk:-0}")
	touch $d/enter
	wait $tl
	echo "set=$set inherited=$inherited launcher=$? command=$(tr '\n' ' ' <$d/launch.out)" \
	    "alive=$(yn alive $th),$(yn alive "${tk:-0}"),$(yn alive $to)" \
	    "shell=$(yn traced $th) child=$(yn traced "${tk:-0}") other=$(yn traced $to)"
	kill $th $tk $to 2>/dev/null
}
got=$(trace_trial ktrace host)
case $got in
"set=yes inherited=yes launcher=0 command=0  alive=yes,yes,yes shell=yes child=yes other=yes")
	ok "control: without a cell, the trace the launcher set on a host shell, the one its child inherited and another process's trace all stay ($got)" ;;
*)	bad "control: a launcher that traces a host process, without a cell: '$got': the next check shows nothing" ;;
esac
got=$(trace_trial ktrace cell)
n=$(field command "$got")
if incell "$n" && [ "$got" = "set=yes inherited=yes launcher=0 command=$n  alive=yes,yes,yes shell=no child=no other=yes" ]; then
	ok "at entry the kernel ends the trace the process set on a host shell and the one that shell's child inherited; another process's trace stays ($got)"
else
	bad "entering a cell after setting a trace on a host process: '$got'"
fi
got=$(trace_trial ktracefd host)
case $got in
"set=yes inherited=yes launcher=0 command=0  alive=yes,yes,yes shell=yes child=yes other=yes")
	ok "control: without a cell, a trace that a helper set, into a file the launcher keeps as descriptor 0, stays ($got)" ;;
*)	bad "control: a launcher whose helper traces a host process, without a cell: '$got': the next check shows nothing" ;;
esac
got=$(trace_trial ktracefd cell)
n=$(field command "$got")
if incell "$n" && [ "$got" = "set=yes inherited=yes launcher=0 command=$n  alive=yes,yes,yes shell=no child=no other=yes" ]; then
	ok "at entry the kernel ends a trace that another process set, into a file the entering process keeps as descriptor 0; a trace into another file stays ($got)"
else
	bad "entering a cell with a helper's trace file as descriptor 0: '$got'"
fi
rm -rf $ge

# ---- a cell's number is given once -------------------------------------------
# Decision GB. No process names a cell: the kernel gives the number to the
# process that asks, and gives none twice before reboot. So nothing has to
# be remembered about a killed cell: nothing can enter it afterwards.
last=$two wrong='' i=0
while [ $i -lt 5 ]; do
	n=$($K cell-exec $U $U $K cell-self 2>&1)
	if incell "$n" && [ "$n" -gt "$last" ]; then last=$n; else wrong="$wrong '$n' after $last;"; fi
	i=$((i + 1))
done
[ -z "$wrong" ] && ok "five cells started one after the other: each number is higher than the last (now $last)" ||
    bad "cell numbers that are not higher than the one before:$wrong"
# A process that was given a cell and has not entered it makes no child:
# the number is not inherited, and the child would run outside every cell.
got=$($K try-pending fork $U $U 2>&1)
[ "$got" = "fork after asking: Resource temporarily unavailable" ] &&
    ok "control: a process forks; once it is given a cell, it cannot fork before it enters ($got)" ||
    bad "a fork between being given a cell and entering it: '$got'"
# A cell killed before its process entered: the process enters and dies
# before the command runs. The control: without the kill the command runs
# and reports the number the kernel gave.
got=$($K try-pending nokill $U $U 2>&1 | tr '\n' ';')
n=${got#cell }
n=${n%% *}
incell "$n" && [ "$got" = "cell $n given;$n;the process: reached its exec, then exit 0;" ] &&
    ok "control: a process that is given cell $n and enters runs its command there" ||
    bad "control: a process given a cell, entering it: '$got': the next check shows nothing"
got=$($K try-pending kill $U $U 2>&1 | tr '\n' ';')
n=${got#cell }
n=${n%% *}
incell "$n" && [ "$got" = "cell $n killed before the entry, 0 signalled;the process: reached its exec, then killed by signal 9;" ] &&
    ok "a cell killed before its process entered: the process lives until its exec, is killed there, and its command does not run (cell $n)" ||
    bad "a cell killed before its process entered: '$got'"
incell "$n" && [ "$($K cell-count $n 2>&1)" = 0 ] && ok "and cell $n holds nothing" ||
    bad "cell '$n', killed before the entry, holds $($K cell-count "$n" 2>&1) processes"
# The mark of that kill stays on the process: it is given no other cell.
# The control: without the kill, asking again gives a higher number.
got=$($K try-pending renew-nokill $U $U 2>&1 | tr '\n' ';')
n=$(echo "$got" | sed -n 's/^cell \([0-9]*\) given;.*/\1/p')
m=$(echo "$got" | sed -n 's/.*;asking again: cell \([0-9]*\) given;$/\1/p')
incell "$n" && incell "$m" && [ "$m" -gt "$n" ] && [ "$got" = "cell $n given;asking again: cell $m given;" ] &&
    ok "control: a process that was given cell $n and asks again is given cell $m" ||
    bad "control: asking for a cell twice: '$got': the next check shows nothing"
got=$($K try-pending renew $U $U 2>&1 | tr '\n' ';')
n=$(echo "$got" | sed -n 's/^cell \([0-9]*\) killed.*/\1/p')
incell "$n" && [ "$got" = "cell $n killed before the entry, 0 signalled;asking again: Operation canceled;" ] &&
    ok "a process whose cell was killed before it entered is given no other cell (cell $n; Operation canceled)" ||
    bad "asking for another cell after the kill of the first: '$got'"
# Only a process with one thread is given a cell: a second thread could be
# in the middle of a fork that began before the request.
got=$($K try-pending thread $U $U 2>&1 | tr '\n' ';')
n=$(echo "$got" | sed -n 's/^asking with one thread: cell \([0-9]*\) given;.*/\1/p')
incell "$n" && [ "$got" = "asking with one thread: cell $n given;asking with two threads: Device busy;" ] &&
    ok "control: a process with one thread is given a cell ($n); one with two threads is not (Device busy)" ||
    bad "a process with two threads asking for a cell: '$got'"
# A number the kernel has not given out names no cell.
refused "a number the kernel has not given out cannot be killed" "No such process" $K cell-kill 2000000000

# The set-user-ID copy of id also runs outside a cell, where load-time
# verification in enforce mode (as on the image) runs only a listed file that
# cannot change: the copy has id's content, and is made immutable too. It is
# on /usr because the image mounts /tmp, /var, /home, /usr/obj and /usr/src
# nosuid, where it would not run as its owner; / and /usr itself allow
# set-ID. Above securelevel 0 the flag cannot be cleared (the image runs at 2), so the copy goes in a
# directory of its own, new for each run (mode 755, so that user $U can reach
# it), and stays until it is cleared at securelevel 0 (single-user) and
# removed. The boot test runs its gates
# (check-setuid: set-ID files must be in the release's inventory;
# check-immutable: immutable files must be listed) before this test, on a new
# layer over the image each run, so a leftover copy never meets them. The run
# inside a cell needs none of this: the kernel does not check there.
imm=/usr/pukara/test-immutable/run.$$
install -d -o root -g wheel -m 755 ${imm%/*} $imm
suid=$imm/id
cp /usr/bin/id $suid && chown root:wheel $suid && chmod 4755 $suid &&
    chflags schg $suid
got=$($K as-user $U $U $suid -u 2>&1)
[ "$got" = 0 ] && ok "outside a cell a set-user-ID program runs as its owner" ||
    bad "outside a cell the set-user-ID copy of id prints '$got' (is /usr nosuid?)"
got=$($K cell-exec $U $U $suid -u 2>&1)
[ "$got" = $U ] && ok "inside a cell the set-user-ID bit is ignored" ||
    bad "inside a cell the set-user-ID copy of id prints '$got'"
# Rules 6 and 7: what only host root may do. Each action is refused in the
# cell (an action allowed there fails the check). Its control is the same
# action by the same user outside every cell. OpenBSD refuses that user too,
# and no process in a cell can be root (rule 4), so the refusal in the cell
# shows nothing about the cell rule: it is printed as untested. Should the
# control ever be allowed, the refusal in the cell becomes a test of the rule.
# ordinary WHAT GOT CTL: GOT is the action's result in the cell, CTL the
# control's (each "exit STATUS: OUTPUT"); both must already have been taken.
ordinary() {
	what=$1 got=$2 ctl=$3
	case $got in
	"exit 0:"*) bad "$what: allowed in a cell: $got" ;;
	*"Operation not permitted"*)
		case $ctl in
		"exit 0:"*) ok "$what (refused in the cell; the same user may outside a cell)" ;;
		*) untested "$what: refused in the cell, but OpenBSD refuses the same user outside a cell too ($ctl); no process in a cell can be root (rule 4)" ;;
		esac ;;
	*) bad "$what: not the kernel's refusal (EPERM): $got" ;;
	esac
}
# sysctl(8) exits 0 when the kernel refuses a write: the outcome is the value
# and the message, not the exit status.
hn=$(sysctl -n kern.hostname)
got=$($K cell-exec $U $U /sbin/sysctl kern.hostname=pukara-cells-test 2>&1)
now=$(sysctl -n kern.hostname)
ctl=$($K as-user $U $U /sbin/sysctl kern.hostname=pukara-cells-test 2>&1)
after=$(sysctl -n kern.hostname)
[ "$now" != "$hn" ] && got="exit 0: kern.hostname became '$now'" || got="exit 1: $got"
[ "$after" != "$hn" ] && ctl="exit 0: kern.hostname became '$after'" || ctl="exit 1: $ctl"
[ "$(sysctl -n kern.hostname)" = "$hn" ] || hostname "$hn"
ordinary "rule 6: inside a cell a privileged sysctl is refused" "$got" "$ctl"
got=$($K cell-exec $U $U $K vexec-mode enforce 2>&1)
got="exit $?: $got"
ctl=$($K as-user $U $U $K vexec-mode enforce 2>&1)
ctl="exit $?: $ctl"
ordinary "rule 7: inside a cell the mode of load-time verification cannot be set" "$got" "$ctl"
got=$($K cell-exec $U $U $K cell-kill $B 2>&1)
got="exit $?: $got"
alive $pb || got="exit 0: the process of cell $B died ($got)"
ctl=$($K as-user $U $U $K cell-kill $C 2>&1)
ctl="exit $?: $ctl"
ordinary "rule 7: inside a cell another cell cannot be killed" "$got" "$ctl"

# ---- the cap ------------------------------------------------------------------
# One cap bounds the threads of a cell. A process that makes threads until
# it is refused stops at the cap; outside a cell the same process is not
# stopped there (the control).
cap=$($K cell-maxproc)
got=$($K as-user $U $U $K try-threads $((cap + 20)) 2>&1)
[ "$got" = "threads made: $((cap + 20)) of $((cap + 20))" ] &&
    ok "control: outside a cell a process makes $((cap + 20)) threads" ||
    bad "control: outside a cell: '$got'"
got=$($K cell-exec $U $U $K try-threads $((cap + 20)) 2>&1)
[ "$got" = "threads made: $((cap - 1)) of $((cap + 20)), then: Resource temporarily unavailable" ] &&
    ok "in a cell a process is refused its thread number $((cap + 1)) (cap $cap)" ||
    bad "in a cell, with the cap at $cap: '$got'"

# ---- destroying a cell -----------------------------------------------------
# Four loops in one cell fork as fast as they can, at the same time. The
# cell fills to the cap and never passes it, and killing the cell must
# still end: after one request to the kernel, not repeated (cell-kill-once;
# cell-kill repeats the request until the cell is empty, which would hide a
# process that the first one missed), the cell empties.
# gone CELL: within 30 seconds no process of the cell is left.
gone() {
	i=0
	while [ "$($K cell-count "$1")" != 0 ] && [ $i -lt 30 ]; do
		sleep 1
		i=$((i + 1))
	done
	[ "$($K cell-count "$1")" = 0 ]
}
loops='for i in 1 2 3 4; do (while :; do /bin/sleep 36000 & done) & done; wait'
$K cell-exec $U $U /bin/sh -c "$loops" >/dev/null 2>&1 &
pf=$!
sleep 2
F=$($K cell-of $pf 2>&1)
incell "$F" || bad "the fork loops did not start in a cell: cell-of says '$F'"
most=0 i=0
while [ $i -lt 20 ]; do
	sleep 1
	n=$($K cell-count "$F")
	[ "$n" -gt $most ] && most=$n
	i=$((i + 1))
done
before=$($K cell-count "$F")
[ "$most" = "$cap" ] && ok "four fork loops fill cell $F to the cap of $cap, and none of 20 counts a second apart is above it" ||
    bad "four fork loops in cell $F: the most processes counted was $most, the cap is $cap"
[ "$before" -gt 2 ] && ok "cell $F now has $before processes" ||
    bad "the fork loops did not start ($before processes)"
n=$($K cell-kill-once "$F" 2>&1)
gone "$F" && ok "one kill of the full cell $F ($n processes signalled), not repeated, leaves it empty" ||
    bad "after one kill of cell $F ('$n' signalled) it still has $($K cell-count "$F") processes"
# The same while a cell is filling, when its loops are forking.
$K cell-exec $U $U /bin/sh -c "$loops" >/dev/null 2>&1 &
pg=$!
sleep 1
G=$($K cell-of $pg 2>&1)
if incell "$G"; then
	held=$($K cell-count "$G")
	n=$($K cell-kill-once "$G" 2>&1)
	gone "$G" && ok "one kill of cell $G while its loops fork ($held of $cap processes counted just before, $n signalled), not repeated, leaves it empty" ||
	    bad "after one kill of the filling cell $G ('$n' signalled) it still has $($K cell-count "$G") processes"
else
	bad "the second set of fork loops did not start in a cell: cell-of says '$G'"
fi
alive $pa && alive $pb && alive $pc && ok "the other cells were not touched" ||
    { bad "a process of another cell died too"; how_ended $pa; how_ended $pb; how_ended $pc; }
got=$($K cell-exec $U $U $K cell-self 2>&1)
incell "$got" && incell "$F" && [ "$got" -gt "$F" ] &&
    ok "a command started after the kill is in a new cell ($got), not in the killed one" ||
    bad "a command started after cell $F was killed reports cell '$got'"
yes "the host kills an empty cell that was killed before, and nothing happens" $K cell-kill "$F"
yes "the host kills cell $A" $K cell-kill $A
yes "the host kills cell $B" $K cell-kill $B
yes "the host kills cell $C" $K cell-kill $C
wait 2>/dev/null
alive $pa || alive $pb || alive $pc && bad "a process of a killed cell is alive" ||
    ok "their processes are gone"

[ $failed = 0 ] && echo "cells: all $passed checks passed; $untested untested (no test is possible here)" ||
    echo "cells: SOME CHECKS FAILED"
exit $failed
