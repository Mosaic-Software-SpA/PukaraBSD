#!/usr/bin/env python3
# Option 2, tests U7 (what a person sees when an update is refused) and A2
# (a genuine release that cannot load its list on its first boot falls back).
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import abdrive  # noqa: E402
from abdrive import AB, K, STATE  # noqa: E402

B = os.environ["PUKARA_BUILD"]
BUNDLES = os.path.join(B, "work", "bundles")
m = abdrive.Machine("a2u7")
files = {}
for name in ("bkey", "btamper", "bbroken"):
    files.update(abdrive.tree(f"in/{name}", os.path.join(BUNDLES, name)))
m.files_in(files, size_mb=64)
IN = "/tmp/pkr-in/in"
try:
    out, lines, sec = m.run_to()
    m.sh(f"{AB} stage {IN}/bkey; echo U7-other-key rc=$?")
    m.sh(f"{AB} stage {IN}/btamper; echo U7-tampered-stage rc=$?", timeout=2400)
    m.off()
    out, lines, sec = m.run_to()
    m.say(f"U7: boot with the tampered bundle staged: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{AB} status")
    m.sh(f"{AB} stage {IN}/bbroken; echo A2-stage rc=$?", timeout=2400)
    m.off()
    out, lines, sec = m.run_to()
    m.say(f"A2: boot that checks and switches: {out} after {sec:.0f} s")
    out, lines, sec = m.run_to()
    m.say(f"A2: first boot of the broken release: {out} after {sec:.0f} s")
    out, lines, sec = m.run_to()
    m.say(f"A2: next boot: {out} after {sec:.0f} s")
    if out == "login":
        m.sh(STATE)
        m.sh(f"{AB} status; disklabel sd1 | grep -E '^  [afjk]:'")
        m.off()
finally:
    m.close()
