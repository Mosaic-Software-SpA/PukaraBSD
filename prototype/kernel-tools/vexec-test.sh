#!/bin/sh
# PROTOTYPE of the PukaraBSD alpha pass. Not to be merged as it is.
#
# Tests of load-time verification (kernel patch 0101), run as root outside
# every cell on a booted image whose rc.securelevel has loaded the signed
# list and set the mode to "enforce".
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

d=/tmp/pukara-vexec-test
rm -rf $d && mkdir -m 755 $d

# An exact copy has the listed content. The list holds content, not paths.
cp /bin/echo $d/same
yes "an exact copy of a listed program runs" $d/same hello

# One byte added to the end: the program would still work, the hash differs.
cp /bin/echo $d/changed && echo >>$d/changed
no "a changed copy of a listed program is refused" $d/changed hello
# The same file again: a refusal must not have been cached as an approval.
no "it is refused the second time too" $d/changed hello

printf '#!/bin/sh\necho unlisted script ran\n' >$d/script && chmod 755 $d/script
no "a script that is not listed is refused when executed" $d/script
yes "the same script still runs when a listed shell is told to read it" /bin/sh $d/script

# A listed file, changed after it verified once: the cache must notice.
cp /bin/echo $d/later
yes "a second exact copy runs" $d/later hello
echo >>$d/later
no "after its content changed it is refused" $d/later hello

# What the run-time linker does with a shared library: map it as code.
no "a file that is not listed cannot be mapped as code" $K try-mmap-exec $d/changed
yes "a listed file can" $K try-mmap-exec /bin/echo
# A file is verified when it is mapped as code. Mapped as data it was not
# verified, so it cannot become code later, listed or not.
no "a file mapped as data cannot be made code afterwards" \
    $K try-mprotect-exec $d/changed
no "not even a listed one" $K try-mprotect-exec /bin/echo

# The mode only rises, and the list is closed.
no "the list takes no more entries" $K vexec-add /etc/pukara/vexec.manifest
case $($K vexec-status) in
mode=enforce*) ok "the mode is still enforce" ;;
*) bad "the mode changed" ;;
esac

# Inside a cell nothing is checked: the cell is its boundary.
chmod 755 $d/changed
yes "inside a cell an unlisted program runs" $K cell-exec 9 $U $U $d/changed hello
$K cell-kill 9 >/dev/null 2>&1

refused=$($K vexec-status | sed 's/.*refused=//')
[ "$refused" -ge 5 ] && ok "the kernel counted $refused refusals" ||
    bad "the kernel counted $refused refusals"
rm -rf $d
[ $failed = 0 ] && echo "vexec: all checks passed" || echo "vexec: SOME CHECKS FAILED"
exit $failed
