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
# Every refusal is checked by its outcome, not by an exit status alone: the
# error (EPERM for a file the kernel refuses), the kernel's count of refusals,
# which must rise by exactly one, and the kernel's log line with the reason.
# The count is read before and after each refusal, so that refusals made
# before this test (the boot test's own probe, say) do not count. A refusal
# of mprotect is EACCES and is neither counted nor logged (rule 10 of the
# list's specification); its control is the same call in a cell, where
# load-time verification does not apply.
#
#   sh vexec-test.sh [path of pukara-kctl]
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
failed=0
ok()  { echo "ok: $*"; }
bad() { echo "FAIL: $*"; failed=1; }
yes() { what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
count() { $K vexec-status | sed -n 's/.*refused=\([0-9][0-9]*\).*/\1/p'; }
log_has() { dmesg | tail -n 40 | grep -q -- "$1"; }

# refused WHAT LOGGED COMMAND...: COMMAND must fail with EPERM, the kernel's
# count must rise by exactly one, and its log must have LOGGED (a pattern:
# "exec of PATH by .*: REASON", or "mmap of ? by .*: REASON" for a mapping,
# which has no name).
counted=0
refused() {
	what=$1 logged=$2
	shift 2
	n0=$(count)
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
		counted=$((counted + 1))
		ok "$what (EPERM; count $n0 to $n1; logged)"
	fi
}

# fails_with WHAT TEXT COMMAND...: COMMAND must fail, saying TEXT.
fails_with() {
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

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
status=$($K vexec-status 2>&1)
echo "status: $status"
case $status in
mode=enforce*) ok "the mode is enforce" ;;
*) bad "the mode is not enforce"; echo "vexec: SOME CHECKS FAILED"; exit 1 ;;
esac
start=$(count)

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
# The in-cell checks below start each command in a cell of its own: the
# kernel gives the numbers.

# Only code that cannot change runs: a listed hash is not enough.
cp /bin/echo $d/same
refused "an exact copy of a listed program that can change is refused" \
    "exec of $d/same by .*: not immutable" $d/same hello

# The list holds content, not paths: an immutable exact copy runs. This is
# the control of the refusals of copies.
cp /bin/echo $imm/same && chflags schg $imm/same
yes "an immutable exact copy of a listed program runs" $imm/same hello
fails_with "an immutable file cannot be opened for writing" "Operation not permitted" \
    sh -c "echo >>$imm/same"
yes "it still runs" $imm/same hello

# One byte added to the end: the program would still work, the hash differs.
cp /bin/echo $imm/changed && echo >>$imm/changed && chflags schg $imm/changed
refused "an immutable changed copy of a listed program is refused" \
    "exec of $imm/changed by .*: not listed" $imm/changed hello
# The same file again: a refusal must not have been cached as an approval.
refused "it is refused the second time too" \
    "exec of $imm/changed by .*: not listed" $imm/changed hello

# Open for writing before it became immutable: the open descriptor could
# still change it, so it is refused until the descriptor is closed.
cp /bin/echo $imm/held
exec 3>>$imm/held
chflags schg $imm/held
refused "a listed immutable file that is open for writing is refused" \
    "exec of $imm/held by .*: open for writing" $imm/held hello
exec 3>&-
yes "once it is closed it runs" $imm/held hello

printf '#!/bin/sh\necho unlisted script ran\n' >$imm/script &&
    chmod 755 $imm/script && chflags schg $imm/script
refused "a script that is not listed is refused when executed" \
    "exec of $imm/script by .*: not listed" $imm/script
yes "the same script still runs when a listed shell is told to read it" /bin/sh $imm/script

# What the run-time linker does with a shared library: map it as code.
refused "a file that is not listed cannot be mapped as code" \
    "mmap of ? by .*: not listed" $K try-mmap-exec $imm/changed
refused "a listed file that can change cannot be mapped as code" \
    "mmap of ? by .*: not immutable" $K try-mmap-exec $d/same
yes "a listed immutable file can" $K try-mmap-exec /bin/echo

# A file is verified when it is mapped as code. Mapped as data it was not
# verified, so it cannot become code later, listed or not: the kernel leaves
# PROT_EXEC out of the mapping's maximum protection, and mprotect fails with
# EACCES, uncounted and unlogged. The control: in a cell, where load-time
# verification does not apply, the same call is allowed, so that the refusal
# is known to come from it.
mprotect_refused() {
	what=$1 file=$2
	n0=$(count)
	out=$($K try-mprotect-exec $file 2>&1)
	st=$?
	n1=$(count)
	ctl=$($K cell-exec $U $U $K try-mprotect-exec $file 2>&1)
	if [ "$ctl" != "mprotect allowed" ]; then
		bad "$what: control: in a cell the same call says '$ctl', so the refusal shows nothing"
	elif [ $st = 0 ]; then
		bad "$what: allowed: $out"
	elif [ "$out" != "mprotect refused: Permission denied" ]; then
		bad "$what: not the refusal by the maximum protection (EACCES): exit $st: $out"
	elif [ "$n1" != "$n0" ]; then
		bad "$what: the kernel's count went from $n0 to $n1; an mprotect refusal is not counted"
	else
		ok "$what (EACCES, not counted; in a cell the same call is allowed)"
	fi
}
mprotect_refused "a file mapped as data cannot be made code afterwards" $imm/changed
mprotect_refused "not even a listed one" /bin/echo

# The mode only rises, and the list is closed. The control is the boot
# itself: rc.securelevel added the list while the mode was off (the boot test
# checks that the kernel holds its hashes).
fails_with "the list takes no more entries" "Operation not permitted" \
    $K vexec-add /etc/pukara/vexec.manifest
case $($K vexec-status) in
mode=enforce*) ok "the mode is still enforce" ;;
*) bad "the mode changed" ;;
esac

# Inside a cell nothing is checked, not even the exec that enters it: the
# cell is its boundary. This copy is neither listed nor immutable. The cell
# is killed afterwards.
cp /bin/echo $d/changed && echo >>$d/changed && chmod 755 $d/changed
n0=$(count)
yes "inside a cell an unlisted program runs" $K cell-exec $U $U $d/changed hello
[ "$(count)" = "$n0" ] && ok "and nothing was counted" ||
    bad "the kernel counted a refusal for the program run in a cell"

# Every refusal above, and nothing else, is in the kernel's count.
total=$(($(count) - start))
if [ "$total" = "$counted" ] && [ "$counted" = 7 ]; then
	ok "the kernel counted $total refusals during this test, one for each refusal checked above"
else
	bad "the kernel counted $total refusals during this test; $counted were checked, 7 expected"
fi
rm -rf $d
[ $failed = 0 ] && echo "vexec: all checks passed" || echo "vexec: SOME CHECKS FAILED"
exit $failed
