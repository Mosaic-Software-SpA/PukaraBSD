#!/usr/bin/env python3
# Exploration X1 for option 2 (run before the test plan was written; it
# changes nothing in the tree, only a throwaway disk layer):
#   F1  which partition the kernel mounts as root when the loader boots
#       sr0j:/bsd from the softraid volume;
#   F2  raw disk writes at securelevel 0 and 2;
#   F3  file flags at securelevel 2: flagged files, new files, directories;
#   T0  an unflagged boot-critical file changed at securelevel 2 survives
#       the reboot (the alpha baseline every option starts from).
# Run: . build/trials/r4-ab/env.sh; vmslot python3 .../x1-explore.py
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import abdrive  # noqa: E402

m = abdrive.Machine("x1-explore")
try:
    # ---- boot 1: single-user, securelevel 0 -------------------------------
    m.boot(single_user=True)
    m.sh("sysctl kern.securelevel; disklabel sd1; fdisk sd1")
    # The disklabel of a GPT disk is one sector after the start of the
    # OpenBSD GPT partition (sys/kern/subr_disk.c, readdoslabel).
    # fdisk prints '   1: OpenBSD   [      532544:     49265966 ]': the start is field 4.
    m.sh("fdisk sd1 | awk '$2 == \"OpenBSD\" {sub(\":\", \"\", $4); print $4 + 1; exit}' >/tmp/labelsec; "
         "s=$(cat /tmp/labelsec); echo labelsec=$s; "
         "dd if=/dev/rsd1c bs=512 skip=$s count=1 2>/dev/null | hexdump -C | head -16", timeout=60)
    # F2 positive control: at securelevel 0 a raw write to a mounted
    # partition and to the label sector works (the same bytes written back).
    m.sh("dd if=/dev/rsd1j of=/tmp/s0 bs=512 skip=1000000 count=1 && "
         "dd if=/tmp/s0 of=/dev/rsd1j bs=512 seek=1000000 count=1 conv=notrunc; echo F2-sl0-j rc=$?")
    m.sh("s=$(cat /tmp/labelsec); dd if=/dev/rsd1c of=/tmp/l0 bs=512 skip=$s count=1 && "
         "dd if=/tmp/l0 of=/dev/rsd1c bs=512 seek=$s count=1 conv=notrunc; echo F2-sl0-label rc=$?")
    # For F1: a copy of the running kernel on partition j (/usr/src).
    m.sh("cp -p /bsd /usr/src/bsd && ls -lo /usr/src/bsd && sha256 /bsd /usr/src/bsd")
    m.sh("cat /etc/boot.conf; ls -lo /etc/boot.conf /etc/rc /etc/rc.securelevel /etc/pukara /bsd")
    m.off()

    # ---- boot 2: multi-user, securelevel 2 ---------------------------------
    m.boot()
    m.sh("sysctl kern.securelevel; /usr/pukara/bin/pukara-kctl vexec-status; mount")
    # F2: raw writes refused at securelevel 2, mounted or not.
    m.sh("dd if=/dev/rsd1j of=/tmp/s2 bs=512 skip=1000000 count=1 && "
         "dd if=/tmp/s2 of=/dev/rsd1j bs=512 seek=1000000 count=1 conv=notrunc; echo F2-sl2-j-mounted rc=$?")
    m.sh("umount /usr/src && dd if=/tmp/s2 of=/dev/rsd1j bs=512 seek=1000000 count=1 conv=notrunc; "
         "echo F2-sl2-j-unmounted rc=$?")
    m.sh("newfs /dev/rsd1j; echo F2-sl2-newfs rc=$?")
    m.sh("s=$(fdisk sd1 | awk '$2 == \"OpenBSD\" {sub(\":\", \"\", $4); print $4 + 1; exit}'); dd if=/dev/rsd1c of=/tmp/l2 bs=512 skip=$s count=1 && "
         "dd if=/tmp/l2 of=/dev/rsd1c bs=512 seek=$s count=1 conv=notrunc; echo F2-sl2-label rc=$?")
    # F3 on the unmounted j, mounted read-write at securelevel 2.
    m.sh("mount -o rw /dev/sd1j /mnt && echo F3-mount-rw-ok; mount | grep /mnt")
    m.sh("mkdir -p /mnt/d1 && echo one >/mnt/d1/f && chflags schg /mnt/d1/f; echo F3-set-schg-new rc=$?; ls -lo /mnt/d1")
    m.sh("echo two >/mnt/d1/f; echo F3-write-schg rc=$?; rm -f /mnt/d1/f; echo F3-rm-schg rc=$?; "
         "mv /mnt/d1/f /mnt/d1/g; echo F3-mv-schg rc=$?; chflags noschg /mnt/d1/f; echo F3-clear-schg rc=$?")
    m.sh("mv /mnt/d1 /mnt/d1.old; echo F3-rename-dir-holding-schg rc=$?; mkdir /mnt/d1 && echo evil >/mnt/d1/f && "
         "chflags schg /mnt/d1/f; echo F3-replace-via-new-dir rc=$?; ls -lo /mnt/d1 /mnt/d1.old")
    m.sh("mkdir /mnt/d2 && chflags schg /mnt/d2; echo F3-schg-dir rc=$?; touch /mnt/d2/x; echo F3-create-in-schg-dir rc=$?; "
         "mv /mnt/d2 /mnt/d3; echo F3-rename-schg-dir rc=$?; ls -lod /mnt/d2")
    m.sh("umount /mnt")
    # F3 on the running system's own /usr: a flagged, listed site script.
    f = "/usr/pukara/libexec/check-sysctl.sh"
    m.sh(f"ls -lo {f}; echo x >>{f}; echo F3-sys-write rc=$?; rm -f {f}; echo F3-sys-rm rc=$?; "
         f"chflags noschg {f}; echo F3-sys-clear rc=$?")
    m.sh("mv /usr/pukara/libexec /usr/pukara/libexec.orig; echo F3-sys-rename-dir rc=$?; "
         "mkdir /usr/pukara/libexec && printf '#!/bin/sh\\necho check-sysctl v2 FROM A RENAMED DIRECTORY\\n' "
         f">{f} && chmod 555 {f} && chflags schg {f}; echo F3-sys-new-file rc=$?; ls -lo /usr/pukara/libexec")
    m.sh(f"/usr/pukara/bin/pukara-kctl vexec-status; {f}; echo F3-exec-v2 rc=$?; "
         "/usr/pukara/bin/pukara-kctl vexec-status; dmesg | grep vexec | tail -2")
    m.sh(f"sh {f}; echo F3-sh-v2 rc=$?")
    m.sh(f"mv {f} /usr/pukara/libexec/v2 2>&1; echo F3-mv-new-schg rc=$?; "
         f"cp /usr/bin/true /usr/pukara/libexec/check-true && chflags schg /usr/pukara/libexec/check-true && "
         "/usr/pukara/libexec/check-true; echo F3-listed-content-other-path rc=$?")
    # /etc on the running root: can root move it aside at securelevel 2?
    m.sh("mv /etc /etc.x; echo F3-rename-etc rc=$?; mv /etc.x /etc; echo F3-rename-back rc=$?; ls -ld /etc")
    # T0: an unflagged boot-critical file changed by root at securelevel 2.
    m.sh("ls -lo /etc/pukara/vexec.mode; echo off >/etc/pukara/vexec.mode; echo T0-write-mode rc=$?; cat /etc/pukara/vexec.mode")
    m.off()

    # ---- boot 3: the loader boots sr0j:/bsd -------------------------------
    booting = m.start(loader="boot sr0j:/bsd")
    root = m.root_line()
    m.say(f"F1: loader booted {booting}; kernel: {root}")
    try:
        m.shell()
        m.sh("mount | head -3; sysctl kern.securelevel; /usr/pukara/bin/pukara-kctl vexec-status; "
             "dmesg | grep -i 'root on\\|pukara:' ; grep pukara: /var/log/messages | tail -5")
        m.off()
    except abdrive.GuestError as error:
        m.say(f"boot 3 did not reach a shell: {error}")
        m.cut("after boot 3 failed")
finally:
    m.close()
