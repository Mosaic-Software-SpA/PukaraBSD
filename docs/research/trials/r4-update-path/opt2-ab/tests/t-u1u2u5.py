#!/usr/bin/env python3
# Option 2, tests U1, U2, U5 and U6's measurements, on one throwaway layer:
# release 0 -> bundle 1 (P-a, P-b) -> bundle 2 (P-a, P-b, P-c), then the
# downgrade attempts (bundle 1 and bundle 0 at stage, a hand-made request
# for release 1 in early boot).
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import abdrive  # noqa: E402
from abdrive import AB, K, LIST_OK, STATE  # noqa: E402

B = os.environ["PUKARA_BUILD"]
BUNDLES = os.path.join(B, "work", "bundles")
m = abdrive.Machine("u1u2u5")
files = {}
for name in ("b1", "b2", "b0"):
    files.update(abdrive.tree(f"in/{name}", os.path.join(BUNDLES, name)))
m.files_in(files, size_mb=200)
IN = "/tmp/pkr-in/in"
try:
    out, lines, sec = m.run_to()
    m.say(f"U6: boot of release 0 to login: {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{AB} status; df -h /var")
    m.sh(f"time {AB} stage {IN}/b1; echo U1-stage rc=$?", timeout=2400)
    m.sh("d=$(awk '$2 == \"/\" {sub(/\\.a$/, \"\", $1); print $1}' /etc/fstab); "
         "mount -o ro $d.j /mnt/ab && mount -o ro $d.k /mnt/ab/usr && df -h /mnt/ab /mnt/ab/usr; "
         "umount /mnt/ab/usr; umount /mnt/ab; " + f"{AB} status")
    m.off()

    out, lines, sec = m.run_to()
    m.say(f"U1/U6: boot that checks and switches: {out} after {sec:.0f} s")
    out, lines, sec = m.run_to()
    m.say(f"U1/U6: first boot of release 1: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh("/usr/pukara/libexec/check-sysctl.sh | sed 3q; echo U1-P-a rc=$?")
    m.sh("/usr/pukara/bin/pkr-update-probe; echo U1-P-b rc=$?")
    m.sh(LIST_OK)
    m.sh("/usr/pukara/libexec/check-immutable.sh; echo U1-check-immutable rc=$?", timeout=300)
    m.sh(f"{K} vexec-status; {AB} status; disklabel sd1 | grep -E '^  [afjk]:'")
    m.sh("d=$(awk '$2 == \"/\" {sub(/\\.a$/, \"\", $1); print $1}' /etc/fstab); "
         "mount -o ro $d.j /mnt/ab && mount -o ro $d.k /mnt/ab/usr && "
         "echo inactive-flagged-files=$(find /mnt/ab -xdev -flags +schg | wc -l) "
         "inactive-usr-flagged=$(find /mnt/ab/usr -xdev -flags +schg | wc -l); umount /mnt/ab/usr; umount /mnt/ab", timeout=300)
    m.sh(f"time {AB} stage {IN}/b2; echo U2-stage rc=$?", timeout=2400)
    m.off()

    out, lines, sec = m.run_to()
    m.say(f"U2/U6: boot that checks and switches: {out} after {sec:.0f} s")
    out, lines, sec = m.run_to()
    m.say(f"U2/U6: first boot of release 2: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh("sysctl kern.version; sysctl kern.osversion")
    m.sh("/usr/pukara/libexec/check-sysctl.sh | sed 2q; /usr/pukara/bin/pkr-update-probe; "
         "/usr/pukara/libexec/check-immutable.sh; echo U2-check-immutable rc=$?", timeout=300)
    m.sh(f"{K} vexec-status; {AB} status; disklabel sd1 | grep -E '^  [afjk]:'; sha256 /bsd")
    # U5: older genuine releases.
    m.sh(f"{AB} stage {IN}/b1; echo U5-stage-b1 rc=$?")
    m.sh(f"{AB} stage {IN}/b0; echo U5-stage-b0 rc=$?")
    m.sh(f"rm -rf /var/pukara/ab/staged && cp -Rp {IN}/b1 /var/pukara/ab/staged && "
         "echo sequence=1 >/var/pukara/ab/request && echo U5-hand-made-request-for-release-1")
    m.off()
    out, lines, sec = m.run_to()
    m.say(f"U5: boot with a request for release 1 on release 2: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{AB} status")
    m.off()
finally:
    m.close()
