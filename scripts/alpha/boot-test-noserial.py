#!/usr/bin/env python3
# Decision GD on a machine without a serial console: the installer writes no
# /etc/boot.conf there, install.site makes an empty one, the file is
# immutable, the check of /etc at boot passes, the system comes up to
# multi-user mode, and check-etc.sh passes on it. Not part of boot-test.py's
# default run: it needs a second image, made by
#
#   make-image.py install --no-serial-console
#
#   boot-test-noserial.py [--keep] [--timeout-scale N]
#
# That image's kernel uses the display as its console, and its /etc/ttys has
# no login on the serial line. So, at every boot, "set tty com0" is typed at
# the boot loader's prompt (the loader itself shows on the serial line
# through the firmware): the kernel's and /etc/rc's messages then come on the
# serial line, which shows the boot passing the check of /etc and reaching
# multi-user mode. For commands, root logs in on the display (ttyC0) through
# QEMU's keyboard (QMP send-key; nothing typed there is logged) and starts
# getty on the serial line by hand; root then logs in there as boot-test.py
# does. Nothing on the disk is changed for that: the image runs on a
# copy-on-write layer, deleted at the end unless --keep.
#
# Output: one line per step, PASS or FAIL (a SKIP only when a check could
# not run), in build/logs/boot-test-noserial-RUN.txt with every command and
# what it printed; the serial console in
# build/logs/boot-test-noserial-RUN-boot.console.log; on a failure to log
# in, a screen dump of the display beside it (.ppm). Exit status 0 only if
# every step passed; 1 if one failed; 2 if the image is missing; 3 if a
# check did not run.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import importlib.util
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import guest  # noqa: E402
from guest import GuestEnded, GuestError  # noqa: E402

_spec = importlib.util.spec_from_file_location("boot_test", os.path.join(HERE, "boot-test.py"))
bt = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(bt)

IMAGE = os.path.join(guest.IMAGES, "pukara-noserial.qcow2")
IMAGE_VARS = os.path.join(guest.IMAGES, "pukara-noserial-vars.fd")
IMAGE_FACTS = os.path.join(guest.IMAGES, "pukara-noserial-image.txt")
SECRETS = os.path.join(guest.IMAGES, "pukara-noserial-secrets")
BOOT_CONF = "/etc/boot.conf"
# The end of /etc/rc: its last message, then date(1).
RC_DONE = re.compile(rb"starting local daemons:[^\n]*\n[^\n]*\b\d\d:\d\d:\d\d\b[^\n]*\d{4}\r*\n")
TERM_ASK = re.compile(rb"TERM = \(\S*\) ")


class DisplayGuest(guest.Guest):
    """guest.Guest with a VGA display (shown nowhere) and a QMP socket to
    type on its keyboard and dump its screen."""

    def __init__(self, *args, qmp_path, **kwargs):
        super().__init__(*args, **kwargs)
        self.qmp_path = qmp_path

    def command(self):
        args = super().command()
        at = args.index("-monitor")
        args[at:at + 2] = ["-monitor", "none", "-vga", "std",
                           "-qmp", f"unix:{self.qmp_path},server=on,wait=off"]
        return args


class QMP:
    def __init__(self, path, wait=60):
        deadline = time.time() + wait
        while True:
            try:
                self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.sock.connect(path)
                break
            except OSError:
                self.sock.close()
                if time.time() > deadline:
                    raise GuestError(f"no QMP socket at {path}")
                time.sleep(0.5)
        self.file = self.sock.makefile("rwb")
        self.read()                       # the greeting
        self.execute("qmp_capabilities")

    def read(self):
        while True:
            line = self.file.readline()
            if not line:
                raise GuestError("QMP: the connection closed")
            message = json.loads(line)
            if "event" not in message:
                return message

    def execute(self, command, arguments=None):
        request = {"execute": command}
        if arguments is not None:
            request["arguments"] = arguments
        self.file.write(json.dumps(request).encode() + b"\n")
        self.file.flush()
        answer = self.read()
        if "error" in answer:
            raise GuestError(f"QMP {command}: {answer['error']}")
        return answer.get("return")

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass


# A US keyboard: the character, and QEMU's key codes for it.
SHIFTED = {"_": "minus", "<": "comma", ">": "dot", "&": "7", "(": "9", ")": "0", '"': "apostrophe",
           "|": "backslash", "$": "4", "?": "slash", ":": "semicolon"}
PLAIN = {" ": "spc", "\n": "ret", "-": "minus", "/": "slash", ".": "dot", "=": "equal", "'": "apostrophe",
         ";": "semicolon", ",": "comma", "\\": "backslash"}


def keys_for(char):
    if char.isascii() and (char.islower() or char.isdigit()):
        return [char]
    if char.isascii() and char.isupper():
        return ["shift", char.lower()]
    if char in PLAIN:
        return [PLAIN[char]]
    if char in SHIFTED:
        return ["shift", SHIFTED[char]]
    raise ValueError(f"no key for {char!r}")


def type_on_display(qmp, text):
    for char in text:
        qmp.execute("send-key", {"keys": [{"type": "qcode", "data": key} for key in keys_for(char)],
                                 "hold-time": 40})
        time.sleep(0.06)


class Run(bt.Run):
    def __init__(self, args):
        args.only = set()
        super().__init__(args)
        self.work = os.path.join(guest.WORK, "boot-test-noserial", self.stamp)
        self.summary = os.path.join(guest.LOGS, f"boot-test-noserial-{self.stamp}.txt")
        self.overlay = os.path.join(self.work, "pukara-noserial.qcow2")
        self.rows, self.details = [], []

    def add(self, step, result, note, detail=""):
        note = " ".join(self.scrub(str(note)).split())
        self.rows.append((step, result, note))
        if detail and detail.strip():
            self.details.append(f"\n---- {step}\n" + self.scrub(detail.strip("\n")))
        bt.say(f"{result}  {step}: {note}")


def boot_multi_user(run, qmp_path):
    """Power on, unlock, type "set tty com0" and boot /bsd, and wait for /etc/rc
    to finish. Returns (guest, the console from the kernel's start, evidence)."""
    os.makedirs(run.work, exist_ok=True)
    made = subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", IMAGE, run.overlay],
                          capture_output=True, text=True)
    if made.returncode != 0:
        raise GuestError(f"qemu-img: {bt.last_line(made.stderr)}")
    variables = os.path.join(run.work, "vars.fd")
    shutil.copyfile(IMAGE_VARS, variables)
    os.chmod(variables, 0o600)
    vm = DisplayGuest(f"boot-test-noserial-{run.stamp}-boot", [(run.overlay, "qcow2", False)],
                      memory=run.memory, smp=run.smp, uefi_vars=variables, secure_boot=True,
                      stdio_signals=False, qmp_path=qmp_path)
    run.guests.append(vm)
    run.consoles.append(vm.log_path)
    seen, started, asked, typed = [], time.time(), False, False
    vm.start()
    while True:
        index = vm.expect([bt.PASSPHRASE, rb"boot> ", bt.BOOTING, rb"(?i)incorrect passphrase"],
                          timeout=run.t(900))
        if index == 0:
            if asked:
                raise GuestError("the boot loader asked for the passphrase again")
            asked = True
            vm.send_secret(run.passphrase + "\r")
            seen.append(f"passphrase asked after {bt.since(started)} s")
        elif index == 1:
            if not typed:
                bt.type_at_loader(run, vm, "set tty com0", seen)
                typed = True
                seen.append("'set tty com0' typed at boot>")
            else:
                bt.type_at_loader(run, vm, "boot /bsd", seen)
        elif index == 2:
            booted = bt.clean(vm.child.match.group(1))
            if not typed:
                raise GuestError(f"the boot loader started {booted} before 'set tty com0' was typed")
            seen.append(f"{booted} booted after {bt.since(started)} s")
            break
        else:
            raise GuestError("the boot loader did not take the passphrase")
    index = vm.expect([RC_DONE, bt.DDB, bt.SINGLE_USER, bt.NO_ROOT, bt.LOGIN], timeout=run.t(1800))
    console = bt.clean(vm.child.before + vm.child.after)
    if index != 0:
        why = {1: "the kernel stopped in ddb", 2: "rc fell back to the single-user shell",
               3: "no root file system", 4: "a login: on the serial line (this image should have none)"}[index]
        raise GuestError(f"the boot did not reach the end of /etc/rc: {why}; see {bt.rel(vm.log_path)}")
    seen.append(f"/etc/rc finished after {bt.since(started)} s")
    return vm, console, seen


def serial_login(run, vm, qmp, label):
    """Log in as root on the display and start getty on the serial line,
    then log in there. Tried three times (the display's getty may not be up
    yet); on failure the screen is dumped beside the console log."""
    command = "(/usr/libexec/getty std.9600 tty00 &)\n"
    for attempt in range(1, 4):
        time.sleep(run.t(10))
        type_on_display(qmp, "root\n")
        time.sleep(run.t(5))
        type_on_display(qmp, run.password + "\n")
        time.sleep(run.t(10))
        type_on_display(qmp, command)
        try:
            vm.expect(bt.LOGIN, timeout=run.t(60))
        except GuestEnded:
            raise
        except GuestError:
            shot = os.path.join(guest.LOGS, f"{label}-screen-{attempt}.ppm")
            try:
                qmp.execute("screendump", {"filename": shot})
            except GuestError:
                pass
            continue
        vm.sendline("root")
        vm.expect(rb"Password:", timeout=run.t(300))
        vm.send_secret(run.password + "\r")
        index = vm.expect([rb"Login incorrect", TERM_ASK, rb"# "], timeout=run.t(300))
        if index == 0:
            raise GuestError("root could not log in on the serial line")
        if index == 1:
            vm.sendline("vt220")
            vm.expect(rb"# ", timeout=run.t(120))
        vm.sendline("set +o emacs +o vi; PS1='PKR''> '")
        vm.shell_prompt(run.t(120))
        return attempt
    raise GuestError(f"no login: on the serial line after 3 tries on the display; screen dumps in "
                     f"{bt.rel(guest.LOGS)}/{label}-screen-N.ppm")


def check(run):
    for path in (IMAGE, IMAGE_VARS, IMAGE_FACTS):
        if not os.path.isfile(path):
            run.add("noserial-image", bt.SKIP, f"no {bt.rel(path)}: run make-image.py install --no-serial-console")
            return 2
    run.passphrase = bt.read_secret(os.path.join(SECRETS, "passphrase"))
    run.password = bt.read_secret(os.path.join(SECRETS, "root-password"))
    if not run.passphrase or not run.password:
        run.add("noserial-image", bt.SKIP, f"no secrets in {bt.rel(SECRETS)}")
        return 2
    run.secrets += [run.passphrase, run.password]
    facts = bt.conf(IMAGE_FACTS)
    run.memory, run.smp = facts.get("memory", "4G"), int(facts.get("smp", "4"))
    if facts.get("console") != "display":
        run.add("noserial-image", bt.FAIL, f"{bt.rel(IMAGE_FACTS)} does not say console=display")
        return 1
    run.add("noserial-image", bt.PASS, f"{bt.rel(IMAGE)}, made {facts.get('created', '?')} with console=display")

    qmp_dir = tempfile.mkdtemp(prefix="pkr-noserial-")
    qmp_path = os.path.join(qmp_dir, "qmp.sock")
    vm = qmp = None
    try:
        try:
            vm, console, seen = boot_multi_user(run, qmp_path)
        except GuestError as error:
            run.add("noserial-boot", bt.FAIL, str(error), bt.console_tail(run.consoles[-1]) if run.consoles else "")
            return 1
        checks = bt.Checks()
        for text, what in (("pukara: load-time verification: mode=enforce", "the list in force"),
                           ("pukara: /etc: ", "the check of /etc passed"),
                           ("starting network daemons", "network daemons started"),
                           ("starting local daemons", "local daemons started")):
            line = next((l.strip() for l in console.splitlines() if text in l), None)
            checks.check(line is not None, f"{what}: {line!r}" if line else f"the console does not show {text!r}")
        bad = [l.strip() for l in console.splitlines() if bt.NOT_IN_FORCE in l or "IS NOT AS THE RELEASE" in l]
        checks.check(not bad, "no stop message of rc" if not bad else f"rc said: {'; '.join(bad)}")
        result, note = checks.outcome()
        lines = [l for l in console.splitlines() if re.search(r"pukara|daemons|securelevel|console", l)]
        run.add("noserial-boot", result, "; ".join(seen) + "; " + note,
                "console, the lines that name pukara, daemons, the securelevel or the console:\n" + "\n".join(lines))

        qmp = QMP(qmp_path)
        try:
            attempt = serial_login(run, vm, qmp, f"boot-test-noserial-{run.stamp}")
        except GuestError as error:
            run.add("noserial-login", bt.FAIL, str(error))
            return 1
        run.add("noserial-login", bt.PASS, f"root logged in on the display (try {attempt}), started getty on "
                "tty00 and logged in there")

        shell = bt.Shell(run, vm)
        checks = bt.Checks(shell)
        _, conf = shell.out(f"stat -f 'size=%z flags=%Sf' {BOOT_CONF}")
        shell.out(f"ls -lo {BOOT_CONF}")
        found = re.search(r"size=(\d+) flags=(\S*)", conf)
        checks.check(bool(found) and found.group(1) == "0", f"{BOOT_CONF} is there and empty ({conf.strip()})"
                     if found and found.group(1) == "0" else f"{BOOT_CONF} is not an empty file: {conf.strip()!r}")
        checks.check(bool(found) and "schg" in found.group(2).split(","), f"{BOOT_CONF} is immutable (schg)"
                     if found and "schg" in found.group(2).split(",") else f"{BOOT_CONF} is not immutable")
        # The control: the case under test is real. The installer was told
        # no serial console, so it left the serial line without a login.
        _, ttys = shell.out("grep -E '^(console|tty00)[[:space:]]' /etc/ttys")
        off = re.search(r"^tty00\s.*\boff\b", ttys, re.M) and re.search(r"^console\s.*\boff\b", ttys, re.M)
        checks.check(bool(off), "control: /etc/ttys has no login on tty00 or console: the installer was told "
                     "of no serial console" if off else f"/etc/ttys enables the serial line: {ttys.strip()!r}")
        _, level = shell.out("sysctl -n kern.securelevel")
        checks.check(level.strip() == "2", f"securelevel {level.strip()}")
        result, note = checks.outcome()
        run.add("noserial-boot-conf", result, note, shell.take())

        status, output = shell.out("sh /usr/pukara/libexec/check-etc.sh </dev/null 2>&1", timeout=1800)
        result, note = bt.delegated(status, output)
        run.add("noserial-check-etc", result, note, shell.take())

        run.add("noserial-shutdown", bt.PASS, f"QEMU exited {bt.halt(run, vm)} s after halt -p")
    finally:
        if qmp:
            qmp.close()
        for each in run.guests:
            each.stop()
        shutil.rmtree(qmp_dir, ignore_errors=True)
    return 0


def main():
    parser = argparse.ArgumentParser(prog="boot-test-noserial.py",
                                     description="Test decision GD on the image made by "
                                                 "make-image.py install --no-serial-console.")
    parser.add_argument("--keep", action="store_true", help="keep the layer and variables of this run")
    parser.add_argument("--timeout-scale", type=float, default=1.0, metavar="N")
    args = parser.parse_args()
    run = Run(args)
    bt.say(f"run {run.stamp}: details will be in {bt.rel(run.summary)}")
    try:
        code = check(run)
    except GuestError as error:
        run.add("boot-test-noserial", bt.FAIL, str(error))
        code = 1
    bt.scrub_files(run.consoles, run.secrets)
    results = [row[1] for row in run.rows]
    if bt.FAIL in results:
        code = 1
    elif code == 0 and bt.SKIP in results:
        code = 3
    if not args.keep:
        shutil.rmtree(run.work, ignore_errors=True)
    width = max(len(row[0]) for row in run.rows)
    table = [f"PukaraBSD alpha boot test without a serial console (decision GD), run {run.stamp}", ""]
    table += [f"{step:<{width}}  {result:<6}  {note}" for step, result, note in run.rows]
    table += ["", f"exit status {code}", f"details: {bt.rel(run.summary)}",
              "serial console: " + " ".join(bt.rel(p) for p in run.consoles)]
    text = run.scrub("\n".join(table) + "\n")
    os.makedirs(os.path.dirname(run.summary), exist_ok=True)
    with open(run.summary, "w", encoding="utf-8") as handle:
        handle.write(text + "\nDetails: the commands run in the guest and what they printed.\n"
                     + "\n".join(run.details) + "\n")
    print("\n" + text, end="")
    sys.exit(code)


if __name__ == "__main__":
    main()
