#!/bin/sh
# PROTOTYPE of the PukaraBSD alpha pass. Not to be merged as it is.
#
# Tests of load-time verification (kernel patch 0101), run as root outside
# every cell on a booted image whose rc.securelevel has loaded the signed
# list and set the mode to "enforce", at securelevel 2 (the first run of it, on the builder guest, was at 1), with the base
# system immutable (install.site). Every file it runs or maps is on /usr, not
# on /tmp: the image mounts /tmp, /home and /var noexec (plans 07 and 26), and
# there the exec fails with EACCES before load-time verification is asked, so
# a refusal by the kernel (EPERM, counted) could not be tested. /usr allows
# execution. It leaves immutable files under /usr/pukara/test-immutable (see
# below).
#
#   sh vexec-test.sh [path of pukara-kctl]
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

K=${1:-/usr/pukara/bin/pukara-kctl}
U=20007
failed=0
ok()  { echo "ok: $*"; }
bad() { echo "FAIL: $*"; failed=1; }
yes() { what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
no()  { what=$1; shift; if "$@" >/dev/null 2>&1; then bad "$what"; else ok "$what"; fi; }

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
status=$($K vexec-status 2>&1)
echo "status: $status"
case $status in
mode=enforce*) ok "the mode is enforce" ;;
*) bad "the mode is not enforce"; echo "vexec: SOME CHECKS FAILED"; exit 1 ;;
esac

# Both directories are on /usr (see the header); /usr/pukara/test-work and
# /usr/pukara/test-immutable may not exist yet.
d=/usr/pukara/test-work/vexec.$$
install -d -o root -g wheel -m 755 ${d%/*}
rm -rf $d && mkdir -m 755 $d
# Immutable copies go in a directory of their own, new for each run. At
# securelevel 1 or 2 the flag cannot be cleared, so these files stay until they
# are cleared at securelevel 0 (single-user) and removed.
imm=/usr/pukara/test-immutable/vexec.$$
install -d -o root -g wheel -m 755 ${imm%/*} $imm
log_has() { dmesg | tail -40 | grep -q "$1"; }

# Only code that cannot change runs: a listed hash is not enough.
cp /bin/echo $d/same
no "an exact copy of a listed program that can change is refused" $d/same hello
log_has "same by .*: not immutable" && ok "the log says it is not immutable" ||
    bad "the log does not say 'not immutable'"

# The list holds content, not paths: an immutable exact copy runs.
cp /bin/echo $imm/same && chflags schg $imm/same
yes "an immutable exact copy of a listed program runs" $imm/same hello
no "an immutable file cannot be opened for writing" sh -c "echo >>$imm/same"
yes "it still runs" $imm/same hello

# One byte added to the end: the program would still work, the hash differs.
cp /bin/echo $imm/changed && echo >>$imm/changed && chflags schg $imm/changed
no "an immutable changed copy of a listed program is refused" $imm/changed hello
log_has "changed by .*: not listed" && ok "the log says it is not listed" ||
    bad "the log does not say 'not listed'"
# The same file again: a refusal must not have been cached as an approval.
no "it is refused the second time too" $imm/changed hello

# Open for writing before it became immutable: the open descriptor could
# still change it, so it is refused until the descriptor is closed.
cp /bin/echo $imm/held
exec 3>>$imm/held
chflags schg $imm/held
no "a listed immutable file that is open for writing is refused" $imm/held hello
log_has "held by .*: open for writing" && ok "the log says it is open for writing" ||
    bad "the log does not say 'open for writing'"
exec 3>&-
yes "once it is closed it runs" $imm/held hello

printf '#!/bin/sh\necho unlisted script ran\n' >$imm/script &&
    chmod 755 $imm/script && chflags schg $imm/script
no "a script that is not listed is refused when executed" $imm/script
yes "the same script still runs when a listed shell is told to read it" /bin/sh $imm/script

# What the run-time linker does with a shared library: map it as code.
no "a file that is not listed cannot be mapped as code" $K try-mmap-exec $imm/changed
no "a listed file that can change cannot be mapped as code" $K try-mmap-exec $d/same
yes "a listed immutable file can" $K try-mmap-exec /bin/echo
# A file is verified when it is mapped as code. Mapped as data it was not
# verified, so it cannot become code later, listed or not.
no "a file mapped as data cannot be made code afterwards" \
    $K try-mprotect-exec $imm/changed
no "not even a listed one" $K try-mprotect-exec /bin/echo

# The mode only rises, and the list is closed.
no "the list takes no more entries" $K vexec-add /etc/pukara/vexec.manifest
case $($K vexec-status) in
mode=enforce*) ok "the mode is still enforce" ;;
*) bad "the mode changed" ;;
esac

# Inside a cell nothing is checked, not even the exec that enters it: the
# cell is its boundary. This copy is neither listed nor immutable. The cell
# is killed afterwards, and a destroyed cell stays destroyed until reboot,
# so each run takes a number of its own, apart from those of cells-test.sh
# (below 201000): a second run in the same boot must not find it dead.
c=$((300000 + $$ % 100000))
cp /bin/echo $d/changed && echo >>$d/changed && chmod 755 $d/changed
yes "inside a cell an unlisted program runs" $K cell-exec $c $U $U $d/changed hello
$K cell-kill $c >/dev/null 2>&1

refused=$($K vexec-status | sed 's/.*refused=//')
[ "$refused" -ge 7 ] && ok "the kernel counted $refused refusals" ||
    bad "the kernel counted $refused refusals"
rm -rf $d
[ $failed = 0 ] && echo "vexec: all checks passed" || echo "vexec: SOME CHECKS FAILED"
exit $failed
