# kernel-gn.py NAME: one change on purpose in the patched kernel tree (the
# current directory), to see that the tests of decisions GN and GK notice.
# A kernel is built from the changed tree and takes /bsd's place on a layer
# over the image of a gate run; cells-test.sh and check-mounts.sh run on it.
#
# Results of 2026-12-12 (kernel of commit 307b1e4, cells-test.sh 123 checks):
#   A  no first look at the terminal: the three entries with a host
#      terminal or /dev/console are killed by the second look, each with
#      its line in the record; six checks of cells-test.sh fail.
#   B  no look at all: the process enters the cell with the terminal; the
#      same six checks fail.
#   C  /mnt looked up from the caller's root: check-mounts.sh fails on the
#      request from inside a chroot; cells-test.sh passes.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC
import io, sys
def edit(p, a, b):
    s = io.open(p).read()
    assert s.count(a) == 1, (p, a[:50], s.count(a))
    io.open(p, "w").write(s.replace(a, b))
K = "sys/kern/kern_pukara.c"
first = '''		if (kind == CELL_FD_HELD)
			return (cell_refuse(p, "a terminal that a session "
			    "controls is its descriptor", fd, 0));
		if (kind == CELL_FD_CONSOLE)
			return (cell_refuse(p, "the console is its "
			    "descriptor", fd, 0));
'''
second = "			if (kind == CELL_FD_HELD || kind == CELL_FD_CONSOLE) {\n"
name = sys.argv[1]
if name in ("A", "B"):		# A: no first look at the terminal
    edit(K, first, "		(void)kind;\n")
if name == "B":			# B: nor the second, at the commit
    edit(K, second, "			if (0) {\n")
if name == "C":			# C: /mnt is looked up from the caller's root
    edit("sys/kern/vfs_syscalls.c", "NOFOLLOW | KERNELPATH, UIO_SYSSPACE,", "NOFOLLOW, UIO_SYSSPACE,")
