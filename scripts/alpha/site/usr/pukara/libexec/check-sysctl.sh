#!/bin/sh
# Part of gate S1 (the mitigation check): kernel settings that a default
# install must have. The other part, what every program file says about
# itself, is checked when the release is assembled (make-release.py).
# Prints one line per setting; exits 1 if one is wrong or missing.
#
# Every value below is what a stock OpenBSD 8.0 amd64 kernel has after boot
# (checked in the builder guest and in the 8.0 source: sys/kern/kern_sig.c,
# sys/kern/kern_sysctl.c, sys/uvm/uvm_mmap.c, sys/dev/dt/dt_dev.c,
# sys/ddb/db_usrreq.c, sys/kern/kern_sched.c, sys/arch/amd64/amd64/machdep.c).
# The gate is about what could change, not about what the alpha changes.
# kern.securelevel is 2 only after /etc/rc has run rc.securelevel (stock
# OpenBSD would have 1 here): the
# gate is meant for a booted system, not for single-user mode.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH

status=0
want() {
	if ! have=$(sysctl -n "$1" 2>/dev/null); then
		echo "MISSING: $1 does not exist on this kernel, expected $2 ($3)"
		status=1
	elif [ "$have" = "$2" ]; then
		echo "ok: $1=$have"
	else
		echo "WRONG: $1=$have, expected $2 ($3)"
		status=1
	fi
}
want kern.securelevel 2 "kernel files and memory closed to root; raw disks read-only, clock not set back, pf rules fixed (plan 02, decision AB)"
want kern.allowkmem 0 "no /dev/mem and /dev/kmem"
want kern.nosuidcoredump 1 "no core files of set-ID programs"
want kern.wxabort 0 "a write-and-execute mapping fails with an error; 1 would kill the process"
want kern.allowdt 0 "no dynamic tracing"
want machdep.allowaperture 0 "no direct access to the graphics hardware"
want hw.smt 0 "no simultaneous multithreading (amd64 blocks it by default)"
want net.inet.ip.forwarding 0 "the host is not a router"
want net.inet6.ip6.forwarding 0 "the host is not a router"
want ddb.panic 0 "a panic dumps and reboots; it does not stop in the debugger, which can read the disk key (third audit, item 18; /etc/sysctl.conf)"
want ddb.console 0 "no way into the debugger from the console (/etc/sysctl.conf; above securelevel 0 it can only be lowered)"
exit $status
