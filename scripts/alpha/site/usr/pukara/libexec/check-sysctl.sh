#!/bin/sh
# Part of gate S1 (the mitigation check): kernel settings that a default
# install must have. The other part, what every program file says about
# itself, is checked when the release is assembled (make-release.py).
# Prints one line per setting; exits 1 if one is wrong.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

status=0
want() {
	have=$(sysctl -n "$1" 2>/dev/null)
	if [ "$have" = "$2" ]; then
		echo "ok: $1=$have"
	else
		echo "WRONG: $1=$have, expected $2 ($3)"
		status=1
	fi
}
want kern.securelevel 1 "the kernel's own files and memory are closed to root"
want kern.allowkmem 0 "no /dev/mem and /dev/kmem"
want kern.nosuidcoredump 1 "no core files of set-ID programs"
want kern.wxabort 0 "a write-and-execute mapping is refused, not ignored"
want kern.allowdt 0 "no dynamic tracing"
want machdep.allowaperture 0 "no direct access to the graphics hardware"
want hw.smt 0 "no simultaneous multithreading"
want net.inet.ip.forwarding 0 "the host is not a router"
want net.inet6.ip6.forwarding 0 "the host is not a router"
want ddb.panic 1 "as shipped by OpenBSD; listed so that a change is seen"
exit $status
