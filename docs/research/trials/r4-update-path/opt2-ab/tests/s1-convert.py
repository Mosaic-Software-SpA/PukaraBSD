#!/usr/bin/env python3
# Setup S1 for option 2, kept in the trial's own image (persist):
#   boot 1, single-user: install pkr-ab, the new rc.securelevel and the
#     release-0 verification list (the alpha's list plus pkr-ab, signed on
#     the host with the trial's test key); "pkr-ab convert"; "pkr-ab specs"
#     to the out disk (the release-0 specs for make-ab-update.py);
#   boot 2, multi-user: test A1 (enforce, securelevel 2, check-immutable,
#     refused 0, status).
# Run: . build/trials/r4-ab/env.sh; vmslot python3 .../s1-convert.py
import hashlib
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import abdrive  # noqa: E402

B = os.environ["PUKARA_BUILD"]
SRC = os.path.normpath(os.path.join(HERE, "../../../../../.."))
IN = os.path.join(B, "work", "s1-in")
os.makedirs(IN, exist_ok=True)
tool = os.path.join(SRC, "scripts/alpha/site/usr/pukara/bin/pkr-ab")
rcsl = os.path.join(SRC, "scripts/alpha/site/etc/rc.securelevel")
with open(os.path.join(B, "release/report/vexec.manifest")) as f:
    listed = dict(re.findall(r"^SHA256 \((.*)\) = ([0-9a-f]{64})$", f.read(), re.M))
listed["/usr/pukara/bin/pkr-ab"] = hashlib.sha256(open(tool, "rb").read()).hexdigest()
man = os.path.join(IN, "vexec.manifest")
with open(man, "w") as f:
    f.write("".join(f"SHA256 ({k}) = {listed[k]}\n" for k in sorted(listed)))
subprocess.run(["signify-openbsd", "-S", "-s", os.path.join(B, "test-keys/pukara-test-release.sec"),
                "-m", man, "-x", man + ".sig"], check=True)
print(f"release-0 list: {len(listed)} paths; pkr-ab {listed['/usr/pukara/bin/pkr-ab']}")

m = abdrive.Machine("s1-convert", persist=True)
m.files_in({"in/pkr-ab": tool, "in/rc.securelevel": rcsl, "in/vexec.manifest": man,
            "in/vexec.manifest.sig": man + ".sig"})
m.out(64)
try:
    m.boot(single_user=True)
    I = "/tmp/pkr-in/in"
    m.sh("sysctl kern.securelevel; ls -lo /usr/pukara/bin | head -4; ls -lo /etc/pukara")
    # Flags of an earlier run (convert sets them) would stop the installs.
    m.sh("chflags noschg /usr/pukara /usr/pukara/bin /usr/pukara/bin/pkr-ab /etc/pukara /etc/pukara/* "
         "/etc/rc.securelevel 2>/dev/null; true")
    m.sh(f"install -o root -g wheel -m 555 {I}/pkr-ab /usr/pukara/bin/pkr-ab && "
         f"install -o root -g wheel -m 644 {I}/rc.securelevel /etc/rc.securelevel && "
         f"install -o root -g wheel -m 644 {I}/vexec.manifest {I}/vexec.manifest.sig /etc/pukara/ && "
         "signify -V -q -p /etc/signify/pukara-test-release.pub -x /etc/pukara/vexec.manifest.sig "
         "-m /etc/pukara/vexec.manifest && echo S1-installed-and-list-verifies")
    m.sh("/usr/pukara/bin/pkr-ab convert; echo S1-convert rc=$?", timeout=600)
    m.sh("cat /etc/fstab; cat /etc/pukara/release; ls -lod / /usr/pukara /usr/pukara/bin /usr/pukara/libexec "
         "/etc/pukara /etc/signify; ls -lo /bsd /etc/rc /etc/rc.securelevel /usr/pukara/bin/pkr-ab /etc/pukara")
    m.sh("df -h / /usr; time /usr/pukara/bin/pkr-ab specs /mnt/pkr-out/specs; echo S1-specs rc=$?; "
         "ls -l /mnt/pkr-out/specs; wc -l /mnt/pkr-out/specs/*.raw", timeout=1800)
    m.off()
    m.fetch_out(os.path.join(B, "work", "release0"))

    m.boot()
    m.sh("sysctl kern.securelevel; /usr/pukara/bin/pukara-kctl vexec-status; "
         "/usr/pukara/libexec/check-immutable.sh; echo A1-check-immutable rc=$?")
    m.sh("/usr/pukara/bin/pkr-ab status; mount; grep -i 'pukara' /var/log/messages | tail -5")
    m.off()
finally:
    m.close()
