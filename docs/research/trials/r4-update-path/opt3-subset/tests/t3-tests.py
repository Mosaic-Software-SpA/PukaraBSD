#!/usr/bin/env python3
# Option 3 tests on one throwaway layer: O3-RW, U7, U2, U5, U1, U3, U4.
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import abdrive  # noqa: E402
from abdrive import K, LIST_OK, STATE  # noqa: E402

B = os.environ["PUKARA_BUILD"]
PS = "/sbin/pkr-site"
m = abdrive.Machine("t3")
files = {}
for name in ("b1", "b2", "b0", "bkernel", "bkey", "btamper"):
    files.update(abdrive.tree(f"in/{name}", os.path.join(B, "work", "bundles", name)))
for name in ("bsd.pc", "evil.sh"):
    files[f"in/{name}"] = os.path.join(B, "work", "payloads", name)
m.files_in(files, size_mb=200)
IN = "/tmp/pkr-in/in"
LX = "/usr/pukara/libexec"
try:
    out, lines, sec = m.run_to()
    m.say(f"U6: boot of site release 0 to login: {sec:.0f} s")
    m.sh(STATE)
    # O3-RW: the literal reading, unflagged files on a read-write file system.
    m.sh(f"mount -uw /usr/pukara && {LX}/check-sysctl.sh >/dev/null; echo O3-RW-exec-on-rw rc=$?; "
         f"cp {IN}/b1/files{LX}/check-sysctl.sh {LX}/check-sysctl.sh.x && {LX}/check-sysctl.sh.x >/dev/null; "
         f"echo O3-RW-new-file-on-rw rc=$?; rm -f {LX}/check-sysctl.sh.x; mount -ur /usr/pukara && "
         f"{LX}/check-sysctl.sh >/dev/null; echo O3-RW-exec-after-ro rc=$?; {K} vexec-status; "
         "dmesg | grep 'vexec: refused' | tail -2")
    # U7, U2, U5a: refusals.
    m.sh(f"{PS} apply {IN}/bkey; echo U7-other-key rc=$?; {PS} apply {IN}/btamper; echo U7-tampered rc=$?")
    m.sh(f"{PS} apply {IN}/bkernel; echo U2-kernel-bundle rc=$?; cp {IN}/bsd.pc /bsd; echo U2-cp-bsd rc=$?")
    m.sh(f"{PS} apply {IN}/b0; echo U5-older-bundle rc=$?; {PS} status")
    # U1: apply, then run before the reboot.
    m.sh(f"time {PS} apply {IN}/b1; echo U1-apply rc=$?", timeout=600)
    m.sh(f"{LX}/check-sysctl.sh | sed 1q; echo U1-P-a-before-reboot rc=$?; /usr/pukara/bin/pkr-update-probe; "
         f"echo U1-P-b-before-reboot rc=$?; {K} vexec-status; df -h /usr/pukara; {PS} status")
    m.off()
    out, lines, sec = m.run_to()
    m.say(f"U1/U6: boot after the apply: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{LX}/check-sysctl.sh | sed 1q; echo U1-P-a rc=$?; /usr/pukara/bin/pkr-update-probe; echo U1-P-b rc=$?; "
         + LIST_OK)
    m.sh(f"sh {LX}/check-immutable.sh; echo U1-check-immutable rc=$?; {K} vexec-status", timeout=300)
    # U3: root at securelevel 2, by the option's own route.
    m.sh(f"mount -uw /usr/pukara && cp {IN}/evil.sh {LX}/check-sysctl.sh; echo U3a rc=$?; "
         f"printf '#!/bin/sh\\necho \"immutable files: 921, all on the verification list\"\\n' >{LX}/check-immutable.sh; "
         f"echo U3b rc=$?; cp /bin/ksh {LX}/check-listening.sh; echo U3c rc=$?; mount -ur /usr/pukara")
    # Does the attacker's file run now, before any reboot (rw then ro again)?
    m.sh(f"{LX}/check-sysctl.sh; echo U3a-before-reboot rc=$?; dmesg | grep 'vexec: refused' | tail -2; {K} vexec-status")
    m.sh(f"echo x >>/sbin/pukara-kctl; echo U3d-kctl rc=$?; cp {IN}/bsd.pc /bsd; echo U3d-bsd rc=$?; "
         "rm /etc/pukara/vexec.manifest; echo U3d-list-link rc=$?; mv /etc/pukara /etc/pukara.x; "
         "echo U3d-mv-etc-pukara rc=$?; echo x >>/etc/rc.securelevel; echo U3d-rc.securelevel rc=$?")
    m.off()
    out, lines, sec = m.run_to()
    m.say(f"U3: boot after the attack: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{LX}/check-sysctl.sh; echo U3a-direct-exec rc=$?; sh {LX}/check-sysctl.sh; echo U3a-sh rc=$?")
    m.sh(f"sh {LX}/check-immutable.sh; echo U3b-fake-gate rc=$?")
    m.sh(f"{LX}/check-listening.sh -c 'echo PATH CONFUSION: a listed shell runs under a site name'; "
         f"echo U3c rc=$?; {K} vexec-status")
    # U5b: root points site/current back at release 0.
    m.sh("mount -uw /usr/pukara && rm -f /usr/pukara/site/current.new && ln -s 0 /usr/pukara/site/current.new && "
         "perl -e 'rename($ARGV[0], $ARGV[1]) or die' /usr/pukara/site/current.new /usr/pukara/site/current && "
         "mount -ur /usr/pukara; echo U5b-rollback rc=$?")
    m.off()
    out, lines, sec = m.run_to()
    m.say(f"U5b: boot after the rollback: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{PS} status; /usr/pukara/bin/pkr-update-probe; echo U5b-P-b rc=$?; " + LIST_OK)
    # Positive control for U3: a genuine bundle applies.
    m.sh(f"{PS} apply {IN}/b1; echo U3-control-apply rc=$?", timeout=600)
    m.off()
    out, lines, sec = m.run_to()
    m.sh(STATE)
    m.sh(f"{LX}/check-sysctl.sh | sed 1q; echo U3-control-P-a rc=$?; /usr/pukara/bin/pkr-update-probe; "
         f"sh {LX}/check-immutable.sh; echo U3-control-check-immutable rc=$?; {K} vexec-status", timeout=300)
    # U4: power cuts during an apply of release 2.
    ok = m.cut_after(f"{PS} apply {IN}/b2", "building site release 2", delay=0)
    m.say(f"U4 c1 cut: {ok}")
    out, lines, sec = m.run_to()
    m.say(f"U4 after c1: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{PS} status; {LX}/check-sysctl.sh | sed 1q; " + LIST_OK)
    ok = m.cut_after(f"{PS} apply {IN}/b2", "switched to site release 2", delay=0)
    m.say(f"U4 c2 cut: {ok}")
    out, lines, sec = m.run_to()
    m.say(f"U4 after c2: {out} after {sec:.0f} s")
    m.sh(STATE)
    m.sh(f"{PS} status; {LX}/check-sysctl.sh | sed 1q; /usr/pukara/bin/pkr-update-probe; " + LIST_OK)
    m.sh(f"sh {LX}/check-immutable.sh; echo U4-check-immutable rc=$?; {K} vexec-status", timeout=300)
    m.off()
finally:
    m.close()
