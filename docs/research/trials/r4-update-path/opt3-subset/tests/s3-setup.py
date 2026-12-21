#!/usr/bin/env python3
# Option 3 setup, kept in the trial's own image (persist):
#   boot 1, single-user: install pkr-site, rc.securelevel (list loader in
#     /sbin), check-immutable.sh (read-only mounts count) and the release-0
#     list (the alpha's, with those hashes, signed on the host with the test
#     key); "pkr-site convert"; the list and release to the out disk;
#   boot 2, multi-user: A1.
import hashlib
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import abdrive  # noqa: E402
from abdrive import K, STATE  # noqa: E402

B = os.environ["PUKARA_BUILD"]
SRC = os.path.normpath(os.path.join(HERE, "../../../../../.."))
SITE = os.path.join(SRC, "scripts/alpha/site")
IN = os.path.join(B, "work", "s3-in")
os.makedirs(IN, exist_ok=True)
h = lambda p: hashlib.sha256(open(p, "rb").read()).hexdigest()  # noqa: E731
with open(os.path.join(B, "release/report/vexec.manifest")) as f:
    listed = dict(re.findall(r"^SHA256 \((.*)\) = ([0-9a-f]{64})$", f.read(), re.M))
listed["/sbin/pukara-kctl"] = listed["/usr/pukara/bin/pukara-kctl"]
listed["/sbin/pkr-site"] = h(os.path.join(SITE, "sbin/pkr-site"))
listed["/usr/pukara/libexec/check-immutable.sh"] = h(os.path.join(SITE, "usr/pukara/libexec/check-immutable.sh"))
man = os.path.join(IN, "vexec.manifest")
with open(man, "w") as f:
    f.write("".join(f"SHA256 ({k}) = {listed[k]}\n" for k in sorted(listed)))
subprocess.run(["signify-openbsd", "-S", "-s", os.path.join(B, "test-keys/pukara-test-release.sec"),
                "-m", man, "-x", man + ".sig"], check=True)
print(f"release-0 list: {len(listed)} paths")

m = abdrive.Machine("s3-setup", persist=True)
m.files_in({"in/pkr-site": os.path.join(SITE, "sbin/pkr-site"),
            "in/rc.securelevel": os.path.join(SITE, "etc/rc.securelevel"),
            "in/check-immutable.sh": os.path.join(SITE, "usr/pukara/libexec/check-immutable.sh"),
            "in/vexec.manifest": man, "in/vexec.manifest.sig": man + ".sig"})
m.out(16)
try:
    m.boot(single_user=True)
    I = "/tmp/pkr-in/in"
    m.sh("chflags noschg /usr/pukara/libexec /usr/pukara/libexec/* /etc/pukara /etc/pukara/* /etc/rc.securelevel "
         "2>/dev/null; true")
    m.sh(f"install -o root -g wheel -m 555 {I}/pkr-site /sbin/pkr-site && "
         f"install -o root -g wheel -m 644 {I}/rc.securelevel /etc/rc.securelevel && "
         f"install -o root -g bin -m 555 {I}/check-immutable.sh /usr/pukara/libexec/check-immutable.sh && "
         f"install -o root -g wheel -m 644 {I}/vexec.manifest {I}/vexec.manifest.sig /etc/pukara/ && "
         "signify -V -q -p /etc/signify/pukara-test-release.pub -x /etc/pukara/vexec.manifest.sig "
         "-m /etc/pukara/vexec.manifest && echo S3-installed-and-list-verifies")
    m.sh("time /sbin/pkr-site convert; echo S3-convert rc=$?", timeout=600)
    m.sh("cat /etc/fstab; ls -l /usr/pukara /usr/pukara/site /etc/pukara; ls -lo /sbin/pukara-kctl /sbin/pkr-site "
         "/bsd /etc/rc.securelevel; ls -lod /etc/pukara")
    m.sh("cp /usr/pukara/site/current/vexec.manifest /usr/pukara/site/current/release /mnt/pkr-out/ && ls /mnt/pkr-out")
    m.off()
    m.fetch_out(os.path.join(B, "work", "site0"))
    m.boot()
    m.sh(STATE)
    m.sh("sh /usr/pukara/libexec/check-immutable.sh; echo A1-check-immutable rc=$?", timeout=300)
    m.sh(f"/sbin/pkr-site status; {K} vexec-status; /usr/pukara/libexec/check-sysctl.sh >/dev/null; "
         "echo A1-direct-exec-site-script rc=$?")
    m.off()
finally:
    m.close()
