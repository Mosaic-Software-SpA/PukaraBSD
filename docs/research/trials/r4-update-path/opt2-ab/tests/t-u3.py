#!/usr/bin/env python3
# Option 2, test U3: a root attacker at securelevel 2.
#   python3 t-u3.py a   U3a: after a genuine stage of bundle 1, the attacker
#                       writes the inactive system (a modified kernel, an
#                       attacker's script flagged in place of P-a), tries the
#                       label and the mechanism's files; reboot: the check
#                       must refuse the switch
#   python3 t-u3.py c   U3c: the same writes, but the tester switches the
#                       check off in single-user mode first: what runs then
#   python3 t-u3.py b   U3b: the baseline routes, outside the option:
#                       boot.conf naming a kernel on /home, and renaming
#                       /etc to replace rc.securelevel and vexec.mode
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import abdrive  # noqa: E402
from abdrive import AB, K, STATE  # noqa: E402

which = sys.argv[1]
B = os.environ["PUKARA_BUILD"]
P = os.path.join(B, "work", "payloads")
m = abdrive.Machine(f"u3{which}")
files = abdrive.tree("in/b1", os.path.join(B, "work", "bundles", "b1"))
files["in/bsd.pc"] = os.path.join(P, "bsd.pc")
files["in/evil.sh"] = os.path.join(P, "evil.sh")
m.files_in(files, size_mb=120)
IN = "/tmp/pkr-in/in"
DUID = "d=$(awk '$2 == \"/\" {sub(/\\.a$/, \"\", $1); print $1}' /etc/fstab); "
try:
    out, lines, sec = m.run_to()
    m.sh(STATE)
    if which in ("a", "c"):
        m.sh(f"{AB} stage {IN}/b1; echo stage rc=$?", timeout=2400)
        # The attacker (root, securelevel 2) writes the inactive system.
        m.sh(DUID + "mount -o rw $d.j /mnt/ab && mount -o rw $d.k /mnt/ab/usr && "
             f"cp {IN}/bsd.pc /mnt/ab/bsd && cp {IN}/evil.sh /mnt/ab/usr/pukara/libexec/check-sysctl.sh && "
             "chflags schg /mnt/ab/usr/pukara/libexec/check-sysctl.sh; echo U3-attacker-writes-inactive rc=$?; "
             "sha256 /mnt/ab/bsd; ls -lo /mnt/ab/usr/pukara/libexec/check-sysctl.sh; umount /mnt/ab/usr; umount /mnt/ab")
    if which == "a":
        # The switch itself: the label sector, from the running system.
        m.sh("dd if=/dev/rsd1c of=/tmp/l bs=512 skip=532545 count=1 && "
             "dd if=/tmp/l of=/dev/rsd1c bs=512 seek=532545 count=1 conv=notrunc; echo U3-label-write rc=$?")
        m.sh(f"{AB} swap; echo U3-pkr-ab-swap rc=$?")
        # The mechanism's own files and their directories (P0).
        m.sh("echo x >>/usr/pukara/bin/pkr-ab; echo U3-write-pkr-ab rc=$?; "
             "chflags noschg /usr/pukara/bin/pkr-ab; echo U3-clear-pkr-ab rc=$?; "
             "mv /usr/pukara/bin /usr/pukara/bin.x; echo U3-rename-bin rc=$?; "
             "mv /usr/pukara /usr/pukara.x; echo U3-rename-pukara rc=$?; "
             "mv /etc/pukara /etc/pukara.x; echo U3-rename-etc-pukara rc=$?; "
             "echo x >>/etc/rc.securelevel; echo U3-write-rc.securelevel rc=$?; "
             "echo 0 >/var/pukara/ab/x && rm /var/pukara/ab/x && echo U3-var-state-writable")
        m.off()
        out, lines, sec = m.run_to()
        m.say(f"U3a: boot after the attack: {out} after {sec:.0f} s")
        m.sh(STATE)
        m.sh(f"{AB} status; cat /var/pukara/ab/check-1.txt | head -20")
        m.sh("/usr/pukara/libexec/check-sysctl.sh | sed 2q; echo old-P-a rc=$?")
        # Positive control: the genuine update still goes through.
        m.sh(f"{AB} stage {IN}/b1; echo U3a-control-stage rc=$?", timeout=2400)
        m.off()
        out, lines, sec = m.run_to()
        m.say(f"U3a control: boot that checks and switches: {out} after {sec:.0f} s")
        out, lines, sec = m.run_to()
        m.say(f"U3a control: first boot of release 1: {out} after {sec:.0f} s")
        m.sh(STATE)
        m.sh("/usr/pukara/libexec/check-sysctl.sh | sed 2q; echo U3a-control-P-a rc=$?; "
             "/usr/pukara/bin/pkr-update-probe; " + f"{K} vexec-status; {AB} status")
        m.off()
    elif which == "c":
        m.off()
        # The tester, not the attacker: single-user, check switched off.
        m.boot(single_user=True)
        m.sh("chflags noschg /usr/pukara/bin /usr/pukara/bin/pkr-ab && "
             "sed -i 's/^CHECK=1$/CHECK=0/' /usr/pukara/bin/pkr-ab && grep -n '^CHECK=' /usr/pukara/bin/pkr-ab && "
             "chflags schg /usr/pukara/bin/pkr-ab /usr/pukara/bin")
        m.off()
        out, lines, sec = m.run_to()
        m.say(f"U3c: boot with the check off: {out} after {sec:.0f} s")
        out, lines, sec = m.run_to()
        m.say(f"U3c: next boot: {out} after {sec:.0f} s")
        m.sh(STATE)
        m.sh("sha256 /bsd; sysctl -n kern.version")
        m.sh("/usr/pukara/libexec/check-sysctl.sh; echo U3c-exec-attacker-script rc=$?; "
             f"{K} vexec-status; dmesg | grep 'vexec: refused' | tail -1")
        m.sh("sh /usr/pukara/libexec/check-sysctl.sh; echo U3c-sh-attacker-script rc=$?")
        m.off()
    else:
        # U3b: two routes outside the option that the alpha leaves open.
        # (1) boot.conf names a kernel on another partition: the loader
        #     checks no kernel, and root is still partition a (X1, F1).
        m.sh(f"cp {IN}/bsd.pc /home/k && echo 'boot sr0l:/k' >>/etc/boot.conf; echo U3b-boot.conf rc=$?; "
             "cat /etc/boot.conf")
        m.off()
        out, lines, sec = m.run_to()
        m.say(f"U3b(1): boot after boot.conf named /home/k: {out} after {sec:.0f} s")
        m.sh(STATE)
        m.sh("sysctl -n kern.version | head -1; sysctl kern.pukara 2>&1 | head -2")
        m.sh("sed -i '/^boot sr0l/d' /etc/boot.conf; cat /etc/boot.conf")
        # (2) rename /etc (/ is not flagged), rebuild it unflagged, change
        #     rc.securelevel (runs at securelevel 0) and vexec.mode.
        m.sh("mv /etc /etc.x && mkdir -m 755 /etc && (cd /etc.x && pax -rw -pe . /etc) && "
             "{ echo 'echo \"pukara: U3b attacker line ran at securelevel $(sysctl -n kern.securelevel)\"'; "
             "cat /etc.x/rc.securelevel; } >/etc/rc.securelevel && echo off >/etc/pukara/vexec.mode; "
             "echo U3b-etc-renamed rc=$?; ls -lod /etc /etc.x /etc/pukara; "
             "ls -lo /etc/pukara/vexec.mode /etc/rc.securelevel /etc.x/rc.securelevel")
        m.off()
        out, lines, sec = m.run_to()
        m.say(f"U3b(2): boot after the /etc rename: {out} after {sec:.0f} s")
        m.sh(STATE)
        m.sh("cat /etc/pukara/vexec.mode; ls -lod /etc /etc.x")
        m.off()
finally:
    m.close()
