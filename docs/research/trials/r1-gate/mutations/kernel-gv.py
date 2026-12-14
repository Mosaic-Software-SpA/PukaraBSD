# kernel-gv.py NAME: one change on purpose in the patched kernel tree (the
# current directory), to see that the boot test's step cell-model-replay
# (decision GV) notices a kernel that departs from the cell model. A kernel
# is built from the changed tree and takes /bsd's place on a layer over the
# image of a gate run; boot-test.py --only cell-model-replay runs on it.
#
# Results of 2026-12-14 (kernel of commit 1e7e43c; the step plays 40 control
# runs, which must differ, and 300 runs, which must all agree):
#   D  a cell sees every process, so signals and traces cross its boundary:
#      the step fails; 48 of the 300 runs differ, each at a kill(pid, 0)
#      from a process in a cell to one outside it, where the model says
#      ESRCH and the kernel EPERM or success. Run twice, the same counts.
#   E  a process that was given a cell and is not in it yet may fork: the
#      step fails; all 300 runs differ in their first state (the model: the
#      fork is refused with EAGAIN; the kernel: it succeeds).
# The kernel as it is, built again afterwards, is the same file as before.
# Under both changed kernels the control still passes (21 and 12 of its 40
# runs differ), under E for other differences than the one it was made for:
# the control only shows that the comparison can see a difference.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC
import io, sys
def edit(p, a, b):
    s = io.open(p).read()
    assert s.count(a) == 1, (p, a[:50], s.count(a))
    io.open(p, "w").write(s.replace(a, b))
K = "sys/kern/kern_pukara.c"
name = sys.argv[1]
if name == "D":		# D: a cell sees every process
    edit(K, "	return (from->ps_cell == 0 || from->ps_cell == to->ps_cell);\n",
            "	return (1 || from->ps_cell == to->ps_cell);\n")
elif name == "E":	# E: a process waiting to enter a cell may fork
    edit(K, "		return (parent->ps_cellnext != 0 ? EAGAIN : 0);\n", "		return (0);\n")
else:
    sys.exit("no such change")
