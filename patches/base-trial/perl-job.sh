#!/bin/sh
# TRIAL ONLY (decisions FI and HB; docs/research/trials/base-build.md).
# Runs as root in the builder guest, on the kept layer and disks of the
# whole-base job, after that job has built and installed the tree.
#   1. perl's own tests (test_harness) on perl as that job built it,
#      without the option: the control.
#   2. Trial patch 6, perl built again from nothing, its compile lines
#      counted with and without -ftrivial-auto-var-init=zero.
#   3. perl's own tests again.
# Every step leaves a stamp, so a second run goes on where the first
# stopped. Nothing is installed.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC
set -u
OUT=/job/out
IN=$(pwd)
SRC=/usr/src
P=$SRC/.pkr
D=$SRC/gnu/usr.bin/perl
JOBS=$(sysctl -n hw.ncpuonline)
[ -f job.conf ] && . ./job.conf
log() { echo "== $(date -u +%Y-%m-%dT%H:%M:%SZ) $*"; }
fsck -y /dev/rsd3a >/dev/null 2>&1; fsck -y /dev/rsd4a >/dev/null 2>&1
mkdir -p /usr/src /usr/obj
mount -o noatime /dev/sd3a /usr/src && mount -o noatime /dev/sd4a /usr/obj || { echo "mounts failed"; exit 1; }
mkdir -p $P/logs $P/stamps /tmp/perlhome && chown build /tmp/perlhome
[ -d $D/obj/. ] || { echo "no object directory for perl: the whole-base job has not run here"; exit 1; }

tests() {	# tests NAME: perl's tests in parallel, as the build user
	log "tests ($1), $JOBS at a time"
	s=$(date +%s)
	(cd $D && su build -c "HOME=/tmp/perlhome TEST_JOBS=$JOBS exec make -f Makefile.bsd-wrapper test_harness") >$P/logs/perl-test-$1.log 2>&1
	echo "exit status $?" >>$P/logs/perl-test-$1.log
	log "tests ($1): $(( $(date +%s) - s )) s; $(tail -1 $P/logs/perl-test-$1.log)"
	grep -E '^(All tests successful|Failed [0-9]+ tests?|Files=|Result:)' $P/logs/perl-test-$1.log | tail -4
}
lines() {	# lines LOG: compile lines of C files, with and without the option
	grep -E '(^|[ /])cc( | .* )-c( | .* )' $1 >/tmp/perl-compiles.txt
	echo "compile lines: $(wc -l </tmp/perl-compiles.txt | tr -d ' '); with the option: $(grep -c -e '-ftrivial-auto-var-init=zero' /tmp/perl-compiles.txt); without: $(grep -c -v -e '-ftrivial-auto-var-init=zero' /tmp/perl-compiles.txt)"
}

if [ ! -f $P/stamps/perl-control ]; then
	grep -c 'PukaraBSD trial (decisions FI and HB)' $D/Makefile.bsd-wrapper >/dev/null && { echo "patch 6 is in the tree already: no control is possible"; exit 1; }
	(cd $D/obj && ./perl -Ilib -V:ccflags -V:optimize) 2>&1 | tee $P/logs/perl-config-control.txt
	tests control
	touch $P/stamps/perl-control
fi
if [ ! -f $P/stamps/perl-rebuilt ]; then
	if ! grep -q 'PukaraBSD trial (decisions FI and HB)' $D/Makefile.bsd-wrapper; then
		(cd $SRC && patch -p1 <$IN/0006-fi-perl-zero-auto-vars.patch) || exit 1
		rm -f $D/Makefile.bsd-wrapper.orig
	fi
	log "perl built again from nothing"
	s=$(date +%s)
	(cd $D && make -f Makefile.bsd-wrapper cleandir >/dev/null 2>&1; chown -R build:wobj $D/obj/. 2>/dev/null
	 umask 007; su build -c "exec make -f Makefile.bsd-wrapper -j$JOBS") >$P/logs/perl-build.log 2>&1
	st=$?
	log "perl build: exit $st after $(( $(date +%s) - s )) s"
	lines $P/logs/perl-build.log | tee $P/logs/perl-lines.txt
	grep -v -e '-ftrivial-auto-var-init=zero' /tmp/perl-compiles.txt | cut -c1-200 | head -20 >$P/logs/perl-without.txt
	[ $st = 0 ] || { tail -20 $P/logs/perl-build.log; cp $P/logs/perl-*.txt $OUT/; gzip -9 -c $P/logs/perl-build.log >$OUT/perl-build.log.gz; exit 1; }
	(cd $D/obj && ./perl -Ilib -V:ccflags -V:optimize) 2>&1 | tee $P/logs/perl-config-patched.txt
	touch $P/stamps/perl-rebuilt
fi
if [ ! -f $P/stamps/perl-patched ]; then
	tests patched
	touch $P/stamps/perl-patched
fi
# The tests that failed, by name, in each run; and the difference.
for n in control patched; do
	sed -n '/^Test Summary Report/,$p' $P/logs/perl-test-$n.log | grep -E '^[^ ].*\(Wstat: ' | awk '{print $1}' | sort >$P/logs/perl-failed-$n.txt
	echo "$n: $(wc -l <$P/logs/perl-failed-$n.txt | tr -d ' ') test files with a failure; $(grep -E '^(Files=|Result:)' $P/logs/perl-test-$n.log | tr '\n' ' ')"
done | tee $P/logs/perl-summary.txt
echo "failing only with the option:"; comm -13 $P/logs/perl-failed-control.txt $P/logs/perl-failed-patched.txt | tee $P/logs/perl-only-patched.txt
echo "failing only without it:"; comm -23 $P/logs/perl-failed-control.txt $P/logs/perl-failed-patched.txt | tee $P/logs/perl-only-control.txt
cp $P/logs/perl-*.txt $OUT/ 2>/dev/null
for f in $P/logs/perl-*.log; do gzip -9 -c $f >$OUT/$(basename $f).gz; done
log "end"
