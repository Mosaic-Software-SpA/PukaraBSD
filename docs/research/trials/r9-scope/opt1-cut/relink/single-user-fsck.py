#!/usr/bin/env python3
"""pkrsession in single-user mode on a disk left unclean (R9-M3, second attempt).

pkrsession checks the file systems with `fsck -p 2>&1 | tail -3` before
/usr is mounted. After a hard stop (R9-M2 ended with the guest unable to
start any dynamically linked program, and the session powered it off),
`tail` is not found on the root file system, fsck dies writing into the
pipe, the file systems stay unclean, `mount -a` refuses /usr read-write, and
the session cannot find its disks (first attempt, 20261203T103452Z). This
wrapper runs the same session with fsck not piped into a program on /usr:
`fsck -p`, then `fsck -y` if preening is not enough (a throwaway layer, so
nothing it repairs is kept). Arguments are pkrsession's.
"""
import sys

sys.path.insert(0, "build/trials/bin")
import pkrsession  # noqa: E402
from pkrsession import bt  # noqa: E402

_out = bt.Shell.out


def out(self, cmd, *args, **kwargs):
    if cmd.startswith("fsck -p 2>&1 | tail -3"):
        cmd = "fsck -p >/dev/null 2>&1 || fsck -y >/dev/null 2>&1; echo fsck=$?" + cmd[len("fsck -p 2>&1 | tail -3"):]
    return _out(self, cmd, *args, **kwargs)


bt.Shell.out = out
sys.argv[0] = "pkrsession.py"
pkrsession.main()
