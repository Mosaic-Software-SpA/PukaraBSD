#!/usr/bin/env python3
# Installer trials, test T2: an interactive install over the serial console,
# answering every question with Enter, then the first boot of the result.
#
#   vmslot python3 t2-interactive.py [--label NAME] [--select-site]
#                  [--timeout-scale N] [--quiet S]
#
# Boots the trial's medium (build/work/image/install-pukara.img, made by
# make-image.py medium) with a fresh target disk and Secure Boot on, moves the
# boot loader's console to com0 (harness, not an answer), chooses (I)nstall,
# and presses Enter at every question. Where the installer refuses an empty
# answer or asks the same question again, it types the least the installer
# accepts and records why. --select-site also types "+site*" once at the set
# list (the alpha's response file has to; the site set is not preselected).
# Then it boots the installed disk once, presses Enter at anything asked
# before login:, logs in as root and records what the defaults gave.
#
# Leaves in build/work/t2/LABEL/: install.txt and firstboot.txt (console
# transcripts as a person would read them, secrets replaced), answers.md (each
# question and the answer given), checks.txt (commands on the installed
# system), result.txt; the console logs are in build/logs/t2-LABEL-*.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import os
import re
import secrets
import shutil
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import trialtools as tt  # noqa: E402
from trialtools import guest, mi  # noqa: E402

CHECKS = (
    "uname -a",
    "sysctl -n kern.version | sed -n 1p",
    "sysctl -n kern.securelevel",
    "rcctl get sshd flags",
    "ps -axo pid,user,comm | awk 'NR == 1 || $3 ~ /sshd/'",
    "netstat -an -f inet | grep LISTEN; netstat -an -f inet6 | grep LISTEN",
    "bioctl softraid0",
    "mount",
    "ls -lo /bsd /bsd.* 2>&1",
    "ls -ld /install.site /etc/rc.securelevel /etc/pukara /usr/pukara 2>&1",
    "test -x /usr/pukara/bin/pukara-kctl && /usr/pukara/bin/pukara-kctl vexec-status 2>&1",
    "cat /etc/fstab",
    "cat /etc/installurl",
    "ls /etc/signify",
    "cat /etc/rc.conf.local 2>&1",
    "ls -l /etc/rc.firsttime* /var/log/install.resp* 2>&1",
    "ls -l /var/mail/root 2>&1; grep '^Subject:' /var/mail/root 2>&1",
    "sed -n 1,6p /etc/motd",
    # Option 3: what the setup at the first boot left.
    "ls -lo /etc/pukara/setup /etc/pukara/approval 2>&1",
    "cat /etc/pukara/setup/done /etc/pukara/setup/answers /etc/pukara/setup/departures 2>&1",
    "grep -c . /var/log/pukara-setup.log; grep -n 'Begin setup\\|accept\\|Apply' /var/log/pukara-setup.log",
)
# Option 3: the setup's console questions. Enter everywhere, except the second
# time the unencrypted-disk screen is shown: Enter there halts the machine
# (its default, stop), and the person who wants to go on must type accept.
SETUP_ANSWERS = [
    (r"^Stop, or accept the unencrypted disk\?", ("seq", ["", "accept"],
                                                  "Enter (stop) halts the boot; the second time, accept")),
]
HALTED = r"press any key to reboot"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--label", default="t2-" + tt.stamp())
    p.add_argument("--select-site", action="store_true")
    p.add_argument("--timeout-scale", type=float, default=3.0)
    p.add_argument("--quiet", type=float, default=5.0, help="seconds of silence before a question is answered")
    a = p.parse_args()
    mi.SCALE = a.timeout_scale

    record = mi.read_record(mi.RECORD)
    mi.check_medium(mi.MEDIUM, record["medium_sha256"])
    work = os.path.join(tt.BUILD, "work", "t2", a.label)
    if os.path.exists(work):
        sys.exit(f"{work} exists")
    os.makedirs(work, mode=0o700)
    target = os.path.join(work, "target.qcow2")
    guest.make_disk(target, mi.DISK_SIZE)
    vars_path = os.path.join(work, "vars.fd")
    shutil.copyfile(mi.SECBOOT_VARS, vars_path)
    os.chmod(vars_path, 0o600)
    password = secrets.token_urlsafe(18)
    tt.write_private(os.path.join(work, "root-password"), password + "\n")

    answers = [
        (r"^System hostname\?", ("retry", "t2host", "no default: Enter gets 'A response is required.' (ask_until)")),
        (r"^Password for root account\?", ("secret", password,
                                           "Enter twice gets 'The root password must be set.'")),
        (r"^Location of sets\? .*\[cd0\]$", ("retry", "disk",
                                                "the default, cd0, is an empty drive: Enter is asked again")),
        (r"INSTALL\.amd64 not found", ("retry", "yes",
                                       "Enter (no) sends the installer back to 'Location of sets?'; "
                                       "the medium has no INSTALL.amd64")),
        (r"^What timezone are you in\?", ("retry", "UTC", "no default here: Enter is asked again")),
    ]
    if a.select_site:
        answers.append((r"^Set name\(s\)\?", ("once", "+site*",
                                               "site80.tgz is not preselected (not in DEFAULTSETS)")))
    result = []

    # ---- the install ---------------------------------------------------------
    vm = guest.Guest(f"{a.label}-install", [(target, "qcow2", False), (mi.MEDIUM, "raw", True)],
                     memory=mi.INSTALL_MEMORY, smp=mi.INSTALL_SMP, uefi_vars=vars_path,
                     secure_boot=True, boot_disk=1)
    with mi.running(vm):
        vm.expect([r"boot> "], timeout=mi.timeout(600))
        vm.sendline("set tty com0")   # the harness's serial console, not an installer answer
        vm.expect(r"boot> ", timeout=mi.timeout(60))
        vm.sendline("boot")
        vm.expect(r"\(I\)nstall, \(U\)pgrade, \(A\)utoinstall or \(S\)hell\? ", timeout=mi.timeout(900))
        welcome = tt.screen(vm.child.before)
        vm.sendline("i")
        con = tt.Console(vm, answers, quiet=a.quiet, scrub=[password])
        try:
            end = con.run_until(done=None, timeout=mi.timeout(3600))
        finally:
            with open(os.path.join(work, "install.txt"), "w") as handle:
                handle.write("\n".join(welcome) + "\n(I)nstall, (U)pgrade, (A)utoinstall or (S)hell? i\n"
                             + con.transcript() + "\n")
            with open(os.path.join(work, "answers.md"), "w") as handle:
                handle.write("Install, serial console, Enter unless stated:\n\n"
                             "| time | question (as shown) | answer | why |\n|---|---|---|---|\n"
                             "| | `boot>` | `set tty com0`, `boot` | harness: the serial console |\n"
                             "| | `(I)nstall, (U)pgrade, (A)utoinstall or (S)hell?` | 'i' | the mode; no default |\n"
                             + "\n".join(con.answers_table().split("\n")[2:]) + "\n")
    result.append(f"install: ended with '{end}'")

    # ---- the first boot --------------------------------------------------------
    vm2 = guest.Guest(f"{a.label}-firstboot", [(target, "qcow2", False)], memory=mi.MEMORY, smp=mi.SMP,
                      uefi_vars=vars_path, secure_boot=True, boot_disk=0, stdio_signals=False)
    lines = []
    with mi.running(vm2):
        con2 = tt.Console(vm2, SETUP_ANSWERS, quiet=a.quiet, scrub=[password])
        try:
            end2 = con2.run_until(done=r"(?<!Last )login: $|" + HALTED, timeout=mi.timeout(1800))
            halts = 0
            while end2 == "done" and re.search(HALTED, con2.raw[-400:]) and halts < 2:
                # The setup halted the machine; a person presses a key to reboot.
                halts += 1
                result.append(f"first boot: the setup halted the machine (time {halts}); a key pressed to reboot")
                con2.events.append((time.strftime("%H:%M:%S"), "Please press any key to reboot.", "Enter",
                                    "the machine halted; reboot"))
                vm2.sendline("")
                end2 = con2.run_until(done=r"(?<!Last )login: $|" + HALTED, timeout=mi.timeout(1800))
            result.append(f"first boot: '{end2}'")
            if end2 == "done":
                vm2.sendline("root")
                vm2.expect(rb"Password:", timeout=mi.timeout(120))
                vm2.send_secret(password + "\r")
                found = vm2.expect([rb"Login incorrect", rb"TERM = \(\S*\) ", rb"# "], timeout=mi.timeout(300))
                if found == 1:
                    vm2.sendline("")
                    vm2.expect(rb"# ", timeout=mi.timeout(120))
                if found == 0:
                    raise guest.GuestError("root's password was refused")
                vm2.sendline("set +o emacs; PS1='PKR''> '")
                vm2.shell_prompt(timeout=mi.timeout(120))
                for command in CHECKS:
                    status, text = vm2.output(command, timeout=mi.timeout(300))
                    lines.append(f"$ {command}    (exit {status})\n{text.rstrip()}")
                vm2.sendline("halt -p")
                vm2.wait_exit(mi.timeout(600))
        finally:
            with open(os.path.join(work, "firstboot.txt"), "w") as handle:
                handle.write(con2.transcript() + "\n")
            with open(os.path.join(work, "checks.txt"), "w") as handle:
                handle.write("\n".join(lines).replace(password, "<secret>") + "\n")
            if con2.events:
                with open(os.path.join(work, "answers.md"), "a") as handle:
                    handle.write("\nFirst boot, before login:\n\n" + con2.answers_table() + "\n")
    with open(os.path.join(work, "result.txt"), "w") as handle:
        handle.write("\n".join(result) + "\n")
    os.remove(target)
    print("\n".join(result))
    print(f"t2: evidence in {work}")


if __name__ == "__main__":
    main()
