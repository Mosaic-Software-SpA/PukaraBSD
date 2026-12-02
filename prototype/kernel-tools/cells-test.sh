#!/bin/sh
# PROTOTYPE of the PukaraBSD alpha pass. Not to be merged as it is.
#
# Tests of the cell label of kernel patch 0101, run as root, outside every
# cell, on a booted image. Prints one line per check and exits 0 only if
# every check passed. Load-time verification may be off or on. It leaves an
# immutable set-user-ID copy of id under /usr/pukara/test-immutable (see
# below).
#
#   sh cells-test.sh [path of pukara-kctl]
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

K=${1:-/usr/pukara/bin/pukara-kctl}
U=20007		# an unprivileged user ID, the same in both cells on purpose
# Two cells of this run. The test destroys both, and a destroyed cell stays
# destroyed until reboot (the kernel never reuses a killed cell number), so
# each run takes numbers of its own: a second run in the same boot must not
# find its cells dead.
A=$((1000 + 2 * ($$ % 100000)))
B=$((A + 1))
failed=0
ok()  { echo "ok: $*"; }
bad() { echo "FAIL: $*"; failed=1; }
# expect WORDS... : the command after "--" must succeed / must fail.
yes() { what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
no()  { what=$1; shift; if "$@" >/dev/null 2>&1; then bad "$what"; else ok "$what"; fi; }
alive() { kill -0 "$1" 2>/dev/null; }

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
if [ "$($K cell-self 2>/dev/null)" = 0 ]; then
	ok "the test runs outside every cell"
else
	bad "the test does not run outside every cell, or the kernel has no cells"
	exit 1
fi

# ---- entering --------------------------------------------------------------
got=$($K cell-exec $A $U $U $K cell-self 2>&1)
[ "$got" = $A ] && ok "a command started in cell $A reports cell $A" ||
    bad "a command started in cell $A reports '$got'"
got=$($K cell-exec $A $U $U /bin/sh -c "$K cell-self" 2>&1)
[ "$got" = $A ] && ok "its child inherits the cell" || bad "a child reports '$got'"
no "a process in a cell cannot name another cell for itself" \
    $K cell-exec $A $U $U $K cell-exec $B $U $U /usr/bin/true
no "the tool refuses user ID 0 in a cell" $K cell-exec $A 0 $U /usr/bin/true
no "the tool refuses group ID 0 in a cell" $K cell-exec $A $U 0 /usr/bin/true
own=$($K session 2>&1)
got=$($K cell-exec $A $U $U $K session 2>&1)
[ -n "$got" ] && [ "$got" != "$own" ] &&
    ok "a command started in a cell has a session of its own" ||
    bad "the cell's session is '$got', the launcher's '$own'"

# ---- two cells, the same user ID -------------------------------------------
$K cell-exec $A $U $U /bin/sleep 600 &
pa=$!
$K cell-exec $B $U $U /bin/sleep 600 &
pb=$!
sleep 2
[ "$($K cell-of $pa 2>&1)" = $A ] && [ "$($K cell-of $pb 2>&1)" = $B ] &&
    ok "the host sees which cell each process is in" ||
    bad "cell-of reports '$($K cell-of $pa 2>&1)' and '$($K cell-of $pb 2>&1)'"

# Without a cell the same user ID may signal: this shows that what stops the
# next checks is the cell and not the ordinary rules.
yes "outside a cell, the same user may signal the process" \
    $K as-user $U $U /bin/kill -0 $pa
no "from cell $B, the same user cannot signal a process of cell $A" \
    $K cell-exec $B $U $U /bin/kill -TERM $pa
alive $pa && ok "the process of cell $A is still alive" || bad "the process of cell $A died"
yes "inside cell $B a process can signal its own cell" \
    $K cell-exec $B $U $U /bin/kill -0 $pb

got=$($K cell-exec $B $U $U /bin/ps -axo pid 2>/dev/null | grep -cx " *$pa")
[ "$got" = 0 ] && ok "from cell $B, ps does not list the process of cell $A" ||
    bad "from cell $B, ps lists the process of cell $A"
got=$($K cell-exec $B $U $U /bin/ps -axo pid 2>/dev/null | grep -cx " *$pb")
[ "$got" = 1 ] && ok "from cell $B, ps lists the process of cell $B" ||
    bad "from cell $B, ps does not list its own cell"
got=$($K cell-exec $B $U $U /bin/ps -axo pid 2>/dev/null | grep -cx " *1")
[ "$got" = 0 ] && ok "from cell $B, ps does not list init" ||
    bad "from cell $B, ps lists init"
no "from cell $B, the cell of a process of cell $A cannot be asked" \
    $K cell-exec $B $U $U $K cell-of $pa
# While kern.global_ptrace is 0, OpenBSD's default, an unprivileged user may
# trace only its own descendants: the ordinary rules would then refuse both
# attaches below, and the first would show nothing about cells. Root may set
# it at any securelevel; it is 1 for these two checks only.
gp=$(sysctl -n kern.global_ptrace)
sysctl kern.global_ptrace=1 >/dev/null 2>&1 ||
    bad "kern.global_ptrace cannot be set to 1: the next two checks mean nothing"
no "from cell $B, a process of cell $A cannot be traced" \
    $K cell-exec $B $U $U $K try-attach $pa
yes "outside a cell, the same user may trace it" \
    $K as-user $U $U $K try-attach $pa
sysctl kern.global_ptrace=$gp >/dev/null 2>&1 ||
    bad "kern.global_ptrace could not be set back to '$gp'"

# ---- the host, seen from a cell --------------------------------------------
# A host process of the same user: from a cell it must not exist.
$K as-user $U $U /bin/sleep 600 &
ph=$!
sleep 1
got=$($K cell-exec $B $U $U /bin/kill -0 $ph 2>&1)
case $got in
*"No such process"*) ok "from cell $B, a host process does not exist for kill" ;;
*) bad "from cell $B, kill of a host process says '$got'" ;;
esac
np=99998
while kill -0 $np 2>/dev/null; do np=$((np - 1)); done
got=$($K cell-exec $B $U $U /bin/kill -0 $np 2>&1)
case $got in
*"No such process"*) ok "the same answer as for a process that does not exist" ;;
*) bad "kill of a missing process says '$got'" ;;
esac
kt=/tmp/pukara-cells-test.kt
rm -rf $kt && mkdir -m 1777 $kt
no "from cell $B, ktrace of a host process is refused" \
    $K cell-exec $B $U $U /usr/bin/ktrace -f $kt/cell -p $ph
yes "outside a cell, the same user may ktrace it" \
    $K as-user $U $U /usr/bin/ktrace -f $kt/host -p $ph
$K as-user $U $U /usr/bin/ktrace -c -p $ph >/dev/null 2>&1
kill $ph 2>/dev/null
rm -rf $kt

# ---- no root in a cell -----------------------------------------------------
# The kernel's own rule, apart from the tool's: the exec that enters a cell
# fails with EPERM while a user or group ID is 0 (real, effective or saved)
# or group 0 is a supplementary group. cell-exec refuses ID 0 before the
# kernel is asked, so these checks use cell-exec-unchecked (for tests only),
# which sets exactly the IDs given. The command prints a marker, its cell
# and its IDs. The control runs it as user and group $U with no
# supplementary group; each refused run differs from the control in one ID.
# A refusal counts only if the command did not run (no marker) and the
# failure is the exec's: exit 126 and the launcher's "exec /bin/sh:
# Operation not permitted", not some other failure of the launcher.
mark=pukara-cells-test-ran.$$
probe="echo $mark cell=\$($K cell-self) uid=\$(id -u) gid=\$(id -g) groups=\$(id -G | tr ' ' ,)"
got=$($K cell-exec-unchecked $A $U $U /bin/sh -c "$probe" 2>&1)
st=$?
[ $st = 0 ] && [ "$got" = "$mark cell=$A uid=$U gid=$U groups=$U" ] &&
    ok "the unchecked launcher starts a command in cell $A as user and group $U" ||
    bad "the unchecked launcher, user and group $U: exit $st, '$got'"
kernel_refuses() {
	what=$1; shift
	got=$($K cell-exec-unchecked $A "$@" /bin/sh -c "$probe" 2>&1)
	st=$?
	case $st:$got in
	*$mark*) bad "$what: the command ran (exit $st): '$got'" ;;
	"126:pukara-kctl: exec /bin/sh: Operation not permitted") ok "$what" ;;
	*) bad "$what: not the exec's refusal (exit $st): '$got'" ;;
	esac
}
kernel_refuses "the kernel refuses user ID 0 in a cell" 0 $U
kernel_refuses "the kernel refuses group ID 0 in a cell" $U 0
kernel_refuses "the kernel refuses supplementary group 0 in a cell" $U $U,0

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
got=$($K cell-exec $A $U $U $suid -u 2>&1)
[ "$got" = $U ] && ok "inside a cell the set-user-ID bit is ignored" ||
    bad "inside a cell the set-user-ID copy of id prints '$got'"
# This check looks at the outcome rather than at an exit status: the value
# must not have changed, and the message must carry the kernel's refusal
# (a launcher that failed would leave the value alone too).
hn=$(sysctl -n kern.hostname)
got=$($K cell-exec $A $U $U /sbin/sysctl kern.hostname=pukara-cells-test 2>&1)
now=$(sysctl -n kern.hostname)
if [ "$now" != "$hn" ]; then
	bad "inside a cell a privileged sysctl set kern.hostname to '$now'"
	hostname "$hn"
else
	case $got in
	*"Operation not permitted"*) ok "inside a cell a privileged sysctl is refused" ;;
	*) bad "inside a cell, a privileged sysctl says '$got'" ;;
	esac
fi
no "inside a cell the mode of load-time verification cannot be set" \
    $K cell-exec $A $U $U $K vexec-mode enforce
no "inside a cell another cell cannot be killed" \
    $K cell-exec $A $U $U $K cell-kill $B

# ---- destroying a cell -----------------------------------------------------
# A process that forks as fast as it can; killing the cell must still end.
$K cell-exec $A $U $U /bin/sh -c 'while :; do /bin/sleep 600 & done' >/dev/null 2>&1 &
sleep 2
before=$($K cell-count $A)
[ "$before" -gt 2 ] && ok "cell $A now has $before processes" ||
    bad "the fork loop did not start ($before processes)"
yes "the host kills cell $A" $K cell-kill $A
[ "$($K cell-count $A)" = 0 ] && ok "cell $A has no process left" ||
    bad "cell $A still has $($K cell-count $A) processes"
alive $pb && ok "cell $B was not touched" || bad "the process of cell $B died too"
no "a destroyed cell cannot be entered again" $K cell-exec $A $U $U /usr/bin/true
yes "the host kills cell $B" $K cell-kill $B
wait 2>/dev/null

[ $failed = 0 ] && echo "cells: all checks passed" || echo "cells: SOME CHECKS FAILED"
exit $failed
