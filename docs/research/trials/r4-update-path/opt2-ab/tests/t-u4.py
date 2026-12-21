#!/usr/bin/env python3
# Option 2, test U4: power cuts (SIGKILL to QEMU) during an update, chained
# on one throwaway layer; after each cut the next boot is examined.
#   c1 during "pkr-ab stage" (copying), then a login into the old system
#   c2 during the early-boot check (mtree)
#   c3 just after the check passed (flagging)
#   c4 just after the label write
#   c5 during the new system's first boot, before it confirms
# then the final boot into the new system and its checks.
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import abdrive  # noqa: E402
from abdrive import AB, K, LIST_OK, STATE  # noqa: E402

B = os.environ["PUKARA_BUILD"]
m = abdrive.Machine("u4")
m.files_in(abdrive.tree("in/b1", os.path.join(B, "work", "bundles", "b1")), size_mb=64)
IN = "/tmp/pkr-in/in"
try:
    out, lines, sec = m.run_to()
    ok = m.cut_after(f"{AB} stage {IN}/b1", r"writing release 1 into the inactive system", delay=25)
    m.say(f"c1 cut during stage: {ok}")

    out, lines, sec = m.run_to()
    m.say(f"after c1: {out} after {sec:.0f} s; lines {lines}")
    m.sh(STATE)
    m.sh(f"{AB} status; /usr/pukara/libexec/check-sysctl.sh | sed 1q")
    m.sh(f"{AB} stage {IN}/b1; echo stage rc=$?", timeout=2400)
    m.off()

    out, lines, sec = m.run_to(cut_at=r"checking release 1", cut_delay=8)
    m.say(f"c2: {out} after {sec:.0f} s")
    out, lines, sec = m.run_to(cut_at=r"matches release 1", cut_delay=0)
    m.say(f"c3: {out} after {sec:.0f} s; lines {lines}")
    out, lines, sec = m.run_to(cut_at=r"label of sd\d switched", cut_delay=0)
    m.say(f"c4: {out} after {sec:.0f} s; lines {lines}")
    out, lines, sec = m.run_to(cut_at=r"root on sd\d+a", cut_delay=1)
    m.say(f"c5: {out} after {sec:.0f} s; lines {lines}")
    out, lines, sec = m.run_to()
    m.say(f"after c5: {out} after {sec:.0f} s; lines {lines}")
    m.sh(STATE)
    m.sh("/usr/pukara/libexec/check-sysctl.sh | sed 1q; /usr/pukara/bin/pkr-update-probe; " + LIST_OK)
    m.sh("/usr/pukara/libexec/check-immutable.sh; echo U4-check-immutable rc=$?", timeout=300)
    m.sh(f"{K} vexec-status; {AB} status; disklabel sd1 | grep -E '^  [afjk]:'")
    m.off()
finally:
    m.close()
