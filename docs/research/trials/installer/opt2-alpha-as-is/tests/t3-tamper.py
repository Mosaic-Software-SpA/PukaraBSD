#!/usr/bin/env python3
# Installer trials, test T3: a tampered set must be refused BEFORE the target
# disk is written.
#
#   vmslot python3 t3-tamper.py [--label NAME] [--timeout-scale N]
#
# The medium is make-image.py's tampered twin (one byte of site80.tgz
# flipped after SHA256.sig was made). The target is a fresh 24G qcow2. Its
# guest-visible content is hashed (qemu-img convert to raw, SHA-256) and its
# data extents listed (qemu-img map):
#   h0  before the guest starts;
#   h1  at the install ramdisk's shell, before the installer runs (positive
#       control: booting the installer writes nothing);
#   h2  after the installer has refused the set and the guest is off.
# At the shell after the refusal it records mount, ls -A /mnt, disklabel,
# fdisk and bioctl; afterwards the target's first sectors (MBR, GPT header).
# The response file is the alpha's (make-image.py), so the installer is
# driven exactly as for the real image.
#
# Leaves build/work/t3/LABEL/result.txt and installer.txt.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import os
import re
import secrets
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import trialtools as tt  # noqa: E402
from trialtools import guest, mi  # noqa: E402

AFTER = ("mount", "ls -A /mnt", "disklabel sd0 2>&1 | sed -n '/^#/,$p'", "fdisk sd0 2>&1 | sed -n 1,12p",
         "bioctl softraid0", "sysctl -n hw.disknames")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--label", default="t3-" + tt.stamp())
    p.add_argument("--timeout-scale", type=float, default=3.0)
    a = p.parse_args()
    mi.SCALE = a.timeout_scale
    record = mi.read_record(mi.RECORD)
    mi.check_medium(mi.TAMPERED, record["tampered_sha256"])
    work = os.path.join(tt.BUILD, "work", "t3", a.label)
    if os.path.exists(work):
        sys.exit(f"{work} exists")
    os.makedirs(work, mode=0o700)
    password, passphrase = secrets.token_urlsafe(18), secrets.token_urlsafe(18)
    handover = mi.handover_disk(os.path.join(work, "handover"), password, passphrase)
    target = os.path.join(work, "target.qcow2")
    guest.make_disk(target, mi.DISK_SIZE)
    vars_path = os.path.join(work, "vars.fd")
    shutil.copyfile(mi.SECBOOT_VARS, vars_path)
    out = []

    def note(line):
        out.append(line)
        print(line, flush=True)

    h0 = tt.disk_hash(target, work)
    m0, _ = tt.disk_map(target)
    note(f"h0 before boot:            {h0}\n{m0}")
    vm = guest.Guest(f"{a.label}-installer", [(target, "qcow2", False), (mi.TAMPERED, "raw", True),
                                               (handover, "raw", True)],
                     memory=mi.INSTALL_MEMORY, smp=mi.INSTALL_SMP, uefi_vars=vars_path,
                     secure_boot=True, boot_disk=1)
    with mi.running(vm):
        mi.installer_shell(vm)
        h1 = tt.disk_hash(target, work, force_share=True)
        m1, _ = tt.disk_map(target, force_share=True)
        note(f"h1 at the ramdisk shell:   {h1}\n{m1}")
        vm.must("cd /dev && sh MAKEDEV sd2 && cd /", timeout=mi.timeout(120))
        vm.must("mkdir -p /tmp/j && tar xf /dev/rsd2c -C /tmp/j && chmod 600 /tmp/j/*", timeout=mi.timeout(120))
        vm.sendline("install -af /tmp/j/install.conf; echo PKRINSTALL=$?=")
        vm.expect(rb"PKRINSTALL=(\d+)=", timeout=mi.timeout(3600))
        status = int(vm.child.match.group(1))
        printed = vm.child.before
        vm.shell_prompt(timeout=mi.timeout(60))
        after = [(c,) + mi.capture(vm, c, wait=300) for c in AFTER]
        vm.sendline("reboot")
        vm.wait_exit(mi.timeout(600))
    lines = tt.screen(printed)
    with open(os.path.join(work, "installer.txt"), "w") as handle:
        handle.write("\n".join(lines) + "\n")
    h2 = tt.disk_hash(target, work)
    m2, data2 = tt.disk_map(target)
    note(f"h2 after the refusal:      {h2}\n{m2}")
    head = tt.read_sectors(target, 0, 2, work)
    mbr_sig = head[510:512] == b"\x55\xaa"
    part_type = head[446 + 4]
    gpt = head[512:520] == b"EFI PART"
    note(f"sector 0: MBR signature {'present' if mbr_sig else 'absent'}, first partition type 0x{part_type:02x}; "
         f"sector 1: GPT header {'present (EFI PART)' if gpt else 'absent'}")
    refusal = "Checksum test for site80.tgz failed. PukaraBSD installs no unverified set."
    evidence = [l for l in lines if re.search(r"Verifying |Signature Verified|Installing |Checksum test|unverified|"
                                              r"crypto chunk|SR CRYPTO|newfs|/dev/rsd|on /mnt|CONGRATULATIONS", l)]
    note("installer lines:\n" + "\n".join("    " + l for l in evidence))
    note(f"installer exit status: {status}")
    for command, code, text in after:
        note(f"after the refusal: $ {command} (exit {code})\n" + "\n".join("    " + l for l in text.rstrip().split("\n")))
    refused = refusal in "\n".join(lines) and status != 0 and not re.search(r"\nInstalling ", "\n" + "\n".join(lines))
    unchanged = h2 == h0
    control = h1 == h0
    note(f"verdict: refusal printed and nothing installed: {refused}; control (h1 == h0): {control}; "
         f"target unchanged (h2 == h0): {unchanged}; data written to the target: {data2} bytes")
    with open(os.path.join(work, "result.txt"), "w") as handle:
        handle.write("\n".join(out).replace(password, "<secret>").replace(passphrase, "<secret>") + "\n")
    shutil.rmtree(os.path.join(work, "handover"), ignore_errors=True)
    os.remove(target)
    print(f"t3: evidence in {work}")


if __name__ == "__main__":
    main()
