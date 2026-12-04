#!/usr/bin/env python3
# T0: the unchanged alpha image (this trial's layer over the shared alpha
# image, before the trial's own image is built). Two boots to login, for the
# boot-time baseline of U6, and the processes started before rc.securelevel
# (for the choice of where the apply step runs). Run under vmslot.
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r4drv  # noqa: E402

st = r4drv.stamp()
base = os.path.join(r4drv.BUILD, "images", "pukara.qcow2")
work = os.path.join(r4drv.WORK, f"t0-{st}")
log = r4drv.Log(os.path.join(work, "t0.log"))
overlay = r4drv.layer(os.path.join(work, "t0.qcow2"), base)
m = r4drv.Machine("r4-t0", overlay)
log(f"T0 baseline {st}; image layer over {base}")
for n in (1, 2):
    outcome = m.boot_watch()
    log(f"boot {n}: {outcome}; timeline {json.dumps(m.timeline[-1])}")
    if outcome != "login":
        sys.exit(1)
    log.cmd(m, "sysctl -n kern.securelevel; /usr/pukara/bin/pukara-kctl vexec-status")
    if n == 1:
        # Daemons and their start times: which ran before rc.securelevel.
        log.cmd(m, "ps -axo lstart,pid,comm | sort -k5 | head -40")
        log.cmd(m, "grep -n 'pukara\\|securelevel' /var/log/messages | tail -5; "
                   "ls -lo /etc/rc /etc/rc.securelevel /etc/pukara /bsd; stat -f '%f %N' / /etc /etc/pukara /usr/pukara")
        log.cmd(m, "df -h; mount")
    m.poweroff()
log(f"done; console logs: {[t['console'] for t in m.timeline]}")
