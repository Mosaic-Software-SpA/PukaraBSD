#!/usr/bin/env python3
# Installer trials, option 3, tests T6 and T7: the setup at the first boot.
#
#   vmslot python3 t67-firstboot.py --answers t6.conf [--label NAME]
#   vmslot python3 t67-firstboot.py --answers t1.conf --inject [--label NAME]
#
# Both start from a qcow2 layer over the disk as the installer left it
# (build/images/pukara-prefirstboot.qcow2, kept by make-image.py install
# --keep-prefirstboot) and its UEFI variables (one copy, kept across the
# boots of a run so that a variable written by one boot is seen by the next).
#
# T6 (default): boot 1 with the answer file on a raw tar disk; the setup's
# test hook writes a UEFI variable (refused by the kernel above securelevel
# 0). After login: the securelevel, the setup's log, the variable read back
# and written again, the marker's flags, rm and chflags on it, the setup run
# by hand. Boot 2 with the same answer disk: the setup must only say that it
# is done. On the host: the variable's name in the UEFI variable store.
#
# T7 (--inject): a single-user boot (pkrsession, securelevel 0, no rc, so no
# setup) removes the schg flag of /usr/bin/banner, a listed file. Then a
# normal boot with the answer file: the setup's check must name the file and
# halt the machine. A last single-user boot shows that nothing was locked.
#
# Leaves build/work/t67/LABEL/: boot*.txt (consoles, secrets removed),
# checks*.txt, result.txt.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import os
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import trialtools as tt  # noqa: E402
from trialtools import guest, mi  # noqa: E402

LOGIN = r"(?<!Last )login: $"
HALTED = r"press any key to reboot"
T6_CHECKS = (
    "sysctl -n kern.securelevel",
    "grep -n 'kern.securelevel\\|test hook\\|Answers from\\|Setup is done\\|Locked' /var/log/pukara-setup.log",
    "perl /usr/pukara/libexec/efivar.pl get PukaraSetupT6",
    "perl /usr/pukara/libexec/efivar.pl set PukaraSetupT6 multi-user",
    "ls -lod /etc/pukara/setup; ls -lo /etc/pukara/setup",
    "rm -f /etc/pukara/setup/done; echo rm=$?",
    "chflags noschg /etc/pukara/setup/done; echo chflags=$?",
    "sh /usr/pukara/libexec/pukara-setup; echo setup=$?",
    "/usr/pukara/bin/pukara-kctl vexec-status",
    "rcctl get sshd flags; ps -axo comm | grep -c '^sshd'; netstat -an -f inet | grep LISTEN",
    "ls -l /etc/rc.firsttime* 2>&1; grep '^Subject:' /var/mail/root",
)
T6_CHECKS_2 = (
    "sysctl -n kern.securelevel",
    "grep -c -- '^--- PukaraBSD setup' /var/log/pukara-setup.log",
)


def bin_dir():
    return os.path.join(os.path.dirname(os.path.dirname(tt.BUILD)), "bin")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--label", default="t67-" + tt.stamp())
    p.add_argument("--answers", required=True)
    p.add_argument("--inject", action="store_true", help="T7: unflag /usr/bin/banner first")
    p.add_argument("--timeout-scale", type=float, default=3.0)
    p.add_argument("--quiet", type=float, default=5.0)
    a = p.parse_args()
    mi.SCALE = a.timeout_scale
    work = os.path.join(tt.BUILD, "work", "t67", a.label)
    if os.path.exists(work):
        sys.exit(f"{work} exists")
    os.makedirs(work, mode=0o700)
    images = os.path.join(tt.BUILD, "images")
    secrets_dir = os.path.join(images, "pukara-secrets")
    with open(os.path.join(secrets_dir, "passphrase")) as f:
        passphrase = f.read().strip()
    with open(os.path.join(secrets_dir, "root-password")) as f:
        password = f.read().strip()
    layer = os.path.join(work, "layer.qcow2")
    subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-b",
                    os.path.join(images, "pukara-prefirstboot.qcow2"), "-F", "qcow2", layer], check=True)
    vars_path = os.path.join(work, "vars.fd")
    shutil.copyfile(os.path.join(images, "pukara-prefirstboot-vars.fd"), vars_path)
    answers_img = None  # --answers none: the console path, nobody's file attached
    if a.answers != "none":
        answers_img = os.path.join(work, "answers.img")
        guest.tar_to_disk(answers_img, {"pukara-setup.conf": a.answers}, size_mb=8)
    result = []

    def note(line):
        result.append(line)
        print(line, flush=True)

    def single_user(name, commands):
        sys.path.insert(0, bin_dir())
        import pkrsession
        pkrsession.bt.IMAGE, pkrsession.bt.IMAGE_VARS = layer, vars_path
        s = pkrsession.Session(label=name, timeout_scale=a.timeout_scale, persist=True)
        s.boot(single_user=True)
        out = []
        for command in commands:
            status, text = s.sh(command)
            out.append(f"$ {command}    (exit {status})\n{text.rstrip()}")
        s.poweroff()
        return out

    def boot(name, checks):
        disks = [(layer, "qcow2", False)] + ([(answers_img, "raw", True)] if answers_img else [])
        vm = guest.Guest(f"{a.label}-{name}", disks,
                         memory=mi.MEMORY, smp=mi.SMP, uefi_vars=vars_path, secure_boot=True,
                         boot_disk=0, stdio_signals=False)
        out = []
        with mi.running(vm):
            con = tt.Console(vm, [(r"^Passphrase:$", ("secret-now", passphrase, "the boot loader"))],
                             quiet=a.quiet, scrub=[passphrase, password])
            try:
                end = con.run_until(done=LOGIN + "|" + HALTED, timeout=mi.timeout(1800))
            except guest.GuestError as error:
                end = f"error: {error}"
            halted = end == "done" and bool(re.search(HALTED, con.raw[-400:]))
            if end == "done" and not halted:
                vm.sendline("root")
                vm.expect(rb"Password:", timeout=mi.timeout(120))
                vm.send_secret(password + "\r")
                found = vm.expect([rb"Login incorrect", rb"TERM = \(\S*\) ", rb"# "], timeout=mi.timeout(300))
                if found == 1:
                    vm.sendline("")
                    vm.expect(rb"# ", timeout=mi.timeout(120))
                if found != 0:
                    vm.sendline("set +o emacs; PS1='PKR''> '")
                    vm.shell_prompt(timeout=mi.timeout(120))
                    for command in checks:
                        status, text = vm.output(command, timeout=mi.timeout(300))
                        out.append(f"$ {command}    (exit {status})\n{text.rstrip()}")
                    vm.sendline("halt -p")
                    vm.wait_exit(mi.timeout(600))
        text = con.transcript()
        with open(os.path.join(work, f"{name}.txt"), "w") as handle:
            handle.write(text + "\n")
        with open(os.path.join(work, f"checks-{name}.txt"), "w") as handle:
            handle.write("\n\n".join(out) + "\n")
        return ("halted" if halted else end), text, out

    if a.inject:
        out = single_user(f"{a.label}-inject", ("sysctl -n kern.securelevel", "ls -lo /usr/bin/banner",
                                                "chflags noschg /usr/bin/banner", "ls -lo /usr/bin/banner", "sync"))
        note("single-user, before the first normal boot:\n" + "\n".join(out))
        end, text, _ = boot("boot1", ())
        note(f"boot 1 (answer file {os.path.basename(a.answers)}): {end}")
        shown = [l for l in text.split("\n") if re.search(r"FAILED|not immutable|stops the boot|Nothing was changed|"
                                                          r"runs again|halted|^  ok ", l)]
        note("boot 1, the setup's lines:\n" + "\n".join("    " + l for l in shown))
        out = single_user(f"{a.label}-after", ("ls -lo /etc/pukara", "ls -lo /etc/pukara/setup 2>&1",
                                               "tail -12 /var/log/pukara-setup.log"))
        note("single-user, after the halt:\n" + "\n".join(out))
    else:
        end, text, out = boot("boot1", T6_CHECKS)
        note(f"boot 1 (answer file {os.path.basename(a.answers)}): {end}")
        note("boot 1, after login:\n" + "\n\n".join(out))
        end2, text2, out2 = boot("boot2", T6_CHECKS_2)
        once = "pukara-setup: setup was done on" in text2 and "Answers from" not in text2
        note(f"boot 2: {end2}; the setup only said it was done: {once}")
        note("boot 2, the setup's line: " + "; ".join(l for l in text2.split("\n") if "pukara-setup:" in l))
        note("boot 2, after login:\n" + "\n\n".join(out2))
        name = "PukaraSetupT6".encode("utf-16-le")
        with open(vars_path, "rb") as f:
            count = f.read().count(name)
        note(f"host: the name PukaraSetupT6 (UTF-16LE) occurs {count} time(s) in the run's UEFI variable store")
    with open(os.path.join(work, "result.txt"), "w") as handle:
        handle.write("\n".join(result).replace(passphrase, "<secret>").replace(password, "<secret>") + "\n")
    os.remove(layer)
    print(f"t67: evidence in {work}")


if __name__ == "__main__":
    main()
