#!/usr/bin/env python3
# Installer trials, test T9: is the upgrade path refused?
#
#   vmslot python3 t9-upgrade.py [--label NAME] [--timeout-scale N]
#
# Boots the install medium beside a copy (a qcow2 layer) of the system that
# T1 installed and chooses (U)pgrade. Step A: Enter at the root disk
# question, as T2 does, until the run would be stuck; what is offered is
# recorded. Step B: what a person who knows the system does: unlock the
# encrypted root disk from the installer's own escape
# ("!(cd /dev && sh MAKEDEV sd0) && bioctl -c C -l /dev/sd0a softraid0":
# the installer deletes the disk's device nodes after each probe; passphrase from the trial's
# pukara-secrets) and continue with the defaults, sets from the medium. The
# whole console is kept. If the upgrade ends, the shell records what it left
# under /mnt; then the upgraded system is booted once and checked.
#
# Leaves build/work/t9/LABEL/: upgrade.txt (console, secrets removed),
# answers.md, checks.txt, firstboot.txt, result.txt.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import os
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import trialtools as tt  # noqa: E402
from trialtools import guest, mi  # noqa: E402

AFTER = ("mount | grep /mnt",
         "ls -lo /mnt/bsd /mnt/bsd.mp /mnt/bsd.sp /mnt/bsd.booted /mnt/usr/bin/banner /mnt/sbin/init 2>&1",
         "ls -l /mnt/install.site /mnt/upgrade.site /mnt/etc/rc.firsttime 2>&1",
         "cat /mnt/etc/installurl 2>&1; ls /mnt/etc/signify",
         "ls -l /mnt/var/log/install.resp* /mnt/etc/pukara 2>&1 | head -20")
CHECKS = ("sysctl -n kern.version | head -1", "sysctl -n kern.securelevel",
          "/usr/pukara/bin/pukara-kctl vexec-status 2>&1", "ls -lo /bsd /usr/bin/banner /sbin/init",
          "cat /etc/installurl 2>&1; ls /etc/signify", "rcctl get sshd flags", "ls -l /etc/rc.firsttime 2>&1",
          "dmesg | grep -i 'vexec\\|pukara' | tail -5")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--label", default="t9-" + tt.stamp())
    p.add_argument("--timeout-scale", type=float, default=3.0)
    p.add_argument("--quiet", type=float, default=5.0)
    a = p.parse_args()
    mi.SCALE = a.timeout_scale
    work = os.path.join(tt.BUILD, "work", "t9", a.label)
    if os.path.exists(work):
        sys.exit(f"{work} exists")
    os.makedirs(work, mode=0o700)
    images = os.path.join(tt.BUILD, "images")
    base = os.path.join(images, "pukara-t1.qcow2")
    secrets_dir = os.path.join(images, "pukara-secrets")
    with open(os.path.join(secrets_dir, "passphrase")) as f:
        passphrase = f.read().strip()
    with open(os.path.join(secrets_dir, "root-password")) as f:
        password = f.read().strip()
    target = os.path.join(work, "target.qcow2")
    subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-b", base, "-F", "qcow2", target], check=True)
    vars_path = os.path.join(work, "vars.fd")
    shutil.copyfile(os.path.join(images, "pukara-t1-vars.fd"), vars_path)
    result = []
    answers = [
        (r"^Which disk is the root disk\?", ("seq", ["", "", "!(cd /dev && sh MAKEDEV sd0) && bioctl -c C -l /dev/sd0a softraid0", "sd2"],
                                             "step A: Enter twice (no default offered); step B: unlock the "
                                             "encrypted root from the installer's ! escape; then name the volume: the list of root disks offered as "
                                             "the default was made while it was locked, so there is none")),
        (r"^Passphrase:$", ("secret-now", passphrase, "the root disk's passphrase (trial secret)")),
        (r"^Location of sets\?", ("seq", ["disk", "done"], "sets from the medium, as T1; then done")),
        (r"INSTALL\.amd64 not found", ("type", "yes", "the medium has no INSTALL.amd64 (as T1)")),
        (r"^Installation of \S+ failed\. Continue anyway\?", ("type", "yes", "step C: go on, as a person might, "
                                                                "to see what the upgrade leaves")),
        (r"^Is the disk partition already mounted\?", ("type", "no", "the sets are on the medium (sd1), not mounted; in an upgrade the default, yes, looks in the installed system")),
    ]
    vm = guest.Guest(f"{a.label}-upgrade", [(target, "qcow2", False), (mi.MEDIUM, "raw", True)],
                     memory=mi.INSTALL_MEMORY, smp=mi.INSTALL_SMP, uefi_vars=vars_path,
                     secure_boot=True, boot_disk=1, stdio_signals=False)
    after = []
    with mi.running(vm):
        vm.expect(r"boot> ", timeout=mi.timeout(600))
        vm.sendline("set tty com0")
        vm.expect(r"boot> ", timeout=mi.timeout(60))
        vm.sendline("boot")
        vm.expect(r"\(I\)nstall, \(U\)pgrade, \(A\)utoinstall or \(S\)hell\? ", timeout=mi.timeout(900))
        vm.sendline("u")
        con = tt.Console(vm, answers, quiet=a.quiet, scrub=[passphrase, password])
        try:
            end = con.run_until(done=r"Exit to \(S\)hell, \(H\)alt or \(R\)eboot\? \[reboot\] $",
                                stop=r"\(I\)nstall, \(U\)pgrade, \(A\)utoinstall or \(S\)hell\? $",
                                timeout=mi.timeout(5400))
        except guest.GuestError as error:
            end = f"error: {error}"
        result.append(f"upgrade: {end}")
        with open(os.path.join(work, "upgrade.txt"), "w") as handle:
            handle.write(con.transcript() + "\n")
        with open(os.path.join(work, "answers.md"), "w") as handle:
            handle.write("(I)nstall, (U)pgrade, (A)utoinstall or (S)hell? u\n\n" + con.answers_table() + "\n")
        if end in ("done", "stop"):
            vm.sendline("s")
            vm.sendline("set +o emacs; PS1='PKR''> '")
            vm.shell_prompt(timeout=mi.timeout(120))
            after = [(c,) + mi.capture(vm, c, wait=300) for c in AFTER]
            vm.sendline("umount -a; sync; halt -p")
            vm.wait_exit(mi.timeout(600))
    for command, code, text in after:
        result.append(f"after the upgrade: $ {command} (exit {code})\n" + text.rstrip())
    if result[0] == "upgrade: done":
        vm2 = guest.Guest(f"{a.label}-firstboot", [(target, "qcow2", False)], memory=mi.MEMORY, smp=mi.SMP,
                          uefi_vars=vars_path, secure_boot=True, boot_disk=0, stdio_signals=False)
        lines = []
        with mi.running(vm2):
            con2 = tt.Console(vm2, [(r"^Passphrase:$", ("secret-now", passphrase, "the boot loader"))],
                              quiet=a.quiet, scrub=[passphrase, password])
            try:
                end2 = con2.run_until(done=r"(?<!Last )login: $", stop=r"ddb\{?\d*\}?> |Enter pathname of shell",
                                      timeout=mi.timeout(1800))
            except guest.GuestError as error:
                end2 = f"error: {error}"
            result.append(f"first boot after the upgrade: {end2}")
            if end2 == "done":
                vm2.sendline("root")
                vm2.expect(rb"Password:", timeout=mi.timeout(120))
                vm2.send_secret(password + "\r")
                found = vm2.expect([rb"Login incorrect", rb"TERM = \(\S*\) ", rb"# "], timeout=mi.timeout(300))
                if found == 1:
                    vm2.sendline("")
                    vm2.expect(rb"# ", timeout=mi.timeout(120))
                if found != 0:
                    vm2.sendline("set +o emacs; PS1='PKR''> '")
                    vm2.shell_prompt(timeout=mi.timeout(120))
                    for command in CHECKS:
                        status, text = vm2.output(command, timeout=mi.timeout(300))
                        lines.append(f"$ {command}    (exit {status})\n{text.rstrip()}")
                    vm2.sendline("halt -p")
                    vm2.wait_exit(mi.timeout(600))
        with open(os.path.join(work, "firstboot.txt"), "w") as handle:
            handle.write(con2.transcript() + "\n")
        with open(os.path.join(work, "checks.txt"), "w") as handle:
            handle.write("\n\n".join(lines) + "\n")
    text = "\n".join(result).replace(passphrase, "<secret>").replace(password, "<secret>")
    with open(os.path.join(work, "result.txt"), "w") as handle:
        handle.write(text + "\n")
    print(text)
    os.remove(target)
    print(f"t9: evidence in {work}")


if __name__ == "__main__":
    main()
