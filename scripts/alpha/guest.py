# Run an OpenBSD or PukaraBSD guest under QEMU and talk to its serial console.
#
# Used by the other alpha scripts; nothing here is specific to one stage.
# A guest never gets a network device: files go in and out as tar archives
# written straight onto small extra disks (see tar_to_disk, tar_from_disk).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import os
import re
import shutil
import subprocess
import sys
import tarfile
import time

import pexpect

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILD = os.environ.get("PUKARA_BUILD", os.path.join(ROOT, "build"))
IMAGES = os.path.join(BUILD, "images")
LOGS = os.path.join(BUILD, "logs")
WORK = os.path.join(BUILD, "work")

OVMF_CODE_SECBOOT = "/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"
OVMF_CODE = "/usr/share/OVMF/OVMF_CODE_4M.fd"
OVMF_VARS = "/usr/share/OVMF/OVMF_VARS_4M.fd"


class GuestError(Exception):
    pass


class GuestEnded(GuestError):
    """QEMU ended while something was expected of the guest. `reason` is
    None if QEMU exited normally (status 0, which is also how -no-reboot
    ends a guest's reboot), else QEMU's own complaint, such as a failed
    assertion, or its exit status: QEMU itself died."""

    def __init__(self, message, reason=None):
        super().__init__(message)
        self.reason = reason


def have_kvm():
    return os.access("/dev/kvm", os.R_OK | os.W_OK)


def default_smp():
    cpus = os.cpu_count() or 2
    return max(1, min(12, cpus - 2))


def accel_args():
    """Hardware virtualization where it exists, emulation otherwise."""
    if have_kvm():
        return ["-accel", "kvm", "-cpu", "host"]
    # A larger translation cache helps long compiles under emulation.
    return ["-accel", "tcg,thread=multi,tb-size=1024", "-cpu", "max"]


def make_disk(path, size):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", path, size], check=True)


def tar_to_disk(path, files, size_mb=64):
    """Write `files` ({name in archive: path on host}) as a tar archive onto a
    new raw disk image. The guest reads it with `tar xf /dev/rsdNc`."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tar"
    with tarfile.open(tmp, "w", format=tarfile.USTAR_FORMAT) as tar:
        for name in sorted(files):
            info = tar.gettarinfo(files[name], arcname=name)
            info.uid = info.gid = 0
            info.uname = info.gname = ""
            if info.isfile():
                with open(files[name], "rb") as handle:
                    tar.addfile(info, handle)
            else:
                tar.addfile(info)
    size = os.path.getsize(tmp)
    total = max(size_mb * 1024 * 1024, ((size + 1024 * 1024) // 512 + 1) * 512)
    with open(tmp, "ab") as handle:
        handle.truncate(total)
    os.replace(tmp, path)


def blank_disk(path, size_mb):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as handle:
        handle.truncate(size_mb * 1024 * 1024)


def tar_from_disk(path, dest):
    """Unpack the tar archive a guest wrote onto a raw disk. The archive is
    untrusted: only regular files with plain relative names are taken."""
    os.makedirs(dest, exist_ok=True)
    taken = []
    with tarfile.open(path, "r:", ignore_zeros=False) as tar:
        for info in tar:
            name = info.name
            while name.startswith("./"):
                name = name[2:]
            parts = name.split("/")
            if (
                not info.isfile()
                or name.startswith("/")
                or any(p in ("", ".", "..") for p in parts)
                or len(name) > 200
            ):
                continue
            target = os.path.join(dest, *parts)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            source = tar.extractfile(info)
            with open(target, "wb") as out:
                shutil.copyfileobj(source, out)
            taken.append(name)
    return taken


class Guest:
    """One QEMU guest with its serial console on a pseudo-terminal.

    disks: list of (path, format, readonly). They attach in list order, so
    the guest sees them as sd0, sd1, ... in that order.

    stdio_signals: by default QEMU takes a Ctrl-C on its terminal as its
    own SIGINT and ends. With False, a Ctrl-C sent to the console reaches
    the guest, which can then interrupt a command that hangs.
    """

    def __init__(self, name, disks, memory="4G", smp=None, uefi_vars=None,
                 secure_boot=False, boot_disk=0, tpm=False, stdio_signals=True):
        self.name = name
        self.disks = disks
        self.memory = memory
        self.smp = smp or default_smp()
        self.uefi_vars = uefi_vars
        self.secure_boot = secure_boot
        self.boot_disk = boot_disk
        self.stdio_signals = stdio_signals
        self.child = None
        self.log_path = os.path.join(LOGS, name + ".console.log")

    def command(self):
        machine = "q35,graphics=off"
        args = ["qemu-system-x86_64", "-name", self.name]
        if self.uefi_vars:
            machine += ",smm=on"
            code = OVMF_CODE_SECBOOT if self.secure_boot else OVMF_CODE
            args += [
                "-global", "driver=cfi.pflash01,property=secure,value=on",
                "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={code}",
                "-drive", f"if=pflash,format=raw,unit=1,file={self.uefi_vars}",
            ]
        args += ["-machine", machine] + accel_args()
        args += ["-smp", str(self.smp), "-m", self.memory]
        # No network device at all, no display, no monitor: the serial
        # console is the only way in.
        if self.stdio_signals:
            serial = ["-serial", "stdio"]
        else:
            serial = ["-chardev", "stdio,id=console,signal=off", "-serial", "chardev:console"]
        args += ["-nic", "none", "-display", "none", "-monitor", "none"] + serial + ["-no-reboot"]
        for index, (path, fmt, readonly) in enumerate(self.disks):
            drive = f"if=none,id=d{index},file={path},format={fmt}"
            if readonly:
                drive += ",readonly=on"
            device = f"virtio-blk-pci,drive=d{index},addr=0x{0x10 + index:x}"
            if index == self.boot_disk:
                device += ",bootindex=0"
            args += ["-drive", drive, "-device", device]
        return args

    def start(self):
        os.makedirs(LOGS, exist_ok=True)
        command = self.command()
        self.log = open(self.log_path, "wb")
        self.log.write(("# " + " ".join(command) + "\n").encode())
        self.log.flush()
        self.child = pexpect.spawn(command[0], command[1:], timeout=120,
                                   encoding=None, maxread=65536,
                                   searchwindowsize=8192)
        # The log gets what the guest prints and what is sent to it, as it
        # always did, but through two separate hooks: pexpect's `logfile`
        # would log every send, and send_secret must be able to send without
        # logging. Nothing is read before expect(), so nothing is missed here.
        self.child.logfile_read = self.log
        self.child.logfile_send = self.log
        self.child.delaybeforesend = 0.05
        return self

    def expect(self, patterns, timeout=120):
        """Wait for one of `patterns` (a list, or one str, bytes or compiled
        pattern) and return its index."""
        if not isinstance(patterns, (list, tuple)):
            patterns = [patterns]
        compiled = [p.encode() if isinstance(p, str) else p for p in patterns]
        try:
            return self.child.expect(compiled, timeout=timeout)
        except pexpect.TIMEOUT:
            raise GuestError(
                f"{self.name}: waited {timeout}s for {patterns!r}; see {self.log_path}")
        except pexpect.EOF:
            reason = self.abnormal_end()
            raise GuestEnded(
                f"{self.name}: QEMU ended while waiting for {patterns!r}"
                + (f" ({reason})" if reason else "") + f"; see {self.log_path}", reason)

    def abnormal_end(self):
        """After QEMU ended: None if it exited with status 0, else the line in
        which it complained (a failed assertion) or its exit status. QEMU's
        own messages arrive on the same terminal as the serial console."""
        tail = (self.child.before or b"")[-8192:]
        if not isinstance(tail, bytes):
            tail = tail.encode()
        lines = tail.decode("utf-8", "replace").replace("\r", "\n").split("\n")
        assertion = next((l.strip() for l in reversed(lines) if "Assertion" in l), None)
        complaint = next((l.strip() for l in reversed(lines)
                          if l.startswith("qemu-system") and "warning" not in l), None)
        try:
            self.child.wait()
        except pexpect.ExceptionPexpect:
            pass  # already reaped: the status is known
        signal, status = self.child.signalstatus, self.child.exitstatus
        if not (assertion or signal or status):
            return None
        return assertion or complaint or (
            f"killed by signal {signal}" if signal else f"exit status {status}")

    def send(self, text):
        self.child.send(text.encode() if isinstance(text, str) else text)

    def sendline(self, text=""):
        self.send(text + "\r")

    def send_secret(self, text):
        """Send a passphrase or a password: like send, but nothing of it goes
        to the log. What the guest prints is still logged, so send this only
        at a prompt that does not echo. The terminal between pexpect and QEMU
        echoes until QEMU puts it in raw mode at start-up; refuse to send
        before that."""
        if self.child.getecho():
            raise GuestError(f"{self.name}: the terminal to QEMU still echoes; secret not sent")
        saved = self.child.logfile, self.child.logfile_send
        self.child.logfile = self.child.logfile_send = None
        try:
            self.send(text)
        finally:
            self.child.logfile, self.child.logfile_send = saved
        if saved[1] is not None:
            saved[1].write(b"<secret, not logged>")
            saved[1].flush()

    def wait_exit(self, timeout):
        """Wait for QEMU to end (the guest powered off or rebooted)."""
        deadline = time.time() + timeout
        while self.child.isalive():
            if time.time() > deadline:
                raise GuestError(f"{self.name}: still running after {timeout}s; see {self.log_path}")
            try:
                self.child.expect(pexpect.EOF, timeout=30)
            except pexpect.TIMEOUT:
                continue
        self.child.close()
        return self.child.exitstatus

    def stop(self):
        if self.child is not None and self.child.isalive():
            self.child.terminate(force=True)
        if getattr(self, "log", None):
            self.log.close()

    # ---- steps common to several stages -------------------------------

    def loader_line(self, command, tries=10):
        """Type `command` at the boot loader's prompt, see the loader echo
        all of it, and only then end the line. On a busy host keys typed at
        the loader were lost several times (the echo stopped inside the
        word, and the loader waited for the rest for as long as the script
        did), so the line is typed again until the loader shows it.
        Control-U first: the loader's "erase the line", for what an earlier
        try left. Returns the number of tries."""
        wanted = re.compile(re.escape(command.encode()))
        for attempt in range(1, tries + 1):
            self.send("\x15" + command)
            try:
                # Not scaled: the echo is there at once or the keys were lost.
                self.expect(wanted, timeout=0.7)
            except GuestEnded:
                raise
            except GuestError:
                continue
            self.end_loader_line()
            return attempt
        raise GuestError(f"{self.name}: the boot loader never showed the typed line {command!r}; see {self.log_path}")

    def end_loader_line(self, tries=5):
        """End the line the boot loader has just echoed, and see the loader
        take it: it starts a new line at once. The key that ends the line
        was lost once too (a session of 2026-12-12: "boot -s" echoed whole,
        then nothing for the 45 minutes the script waited), so it is sent
        again until the loader moves on. Returns the number of times it was
        sent."""
        for sent in range(1, tries + 1):
            self.send("\r")
            try:
                # Not scaled, like the echo: the new line is there at once.
                self.expect(rb"[\r\n]", timeout=3)
            except GuestEnded:
                raise
            except GuestError:
                continue
            return sent
        raise GuestError(f"{self.name}: the boot loader showed the typed line and did not take its end, "
                         f"sent {tries} times; see {self.log_path}")

    def boot_prompt_serial(self, timeout=300):
        """At the OpenBSD boot loader's prompt, move the console to the first
        serial port and boot. The loader starts on the firmware console, which
        QEMU also shows on the serial port (graphics=off)."""
        self.expect(r"boot> ", timeout=timeout)
        # Any key stops the loader's five-second countdown.
        self.loader_line("set tty com0")
        self.expect(r"boot> ", timeout=60)
        self.loader_line("boot")

    def shell_prompt(self, timeout=60):
        self.expect(r"PKR> ", timeout=timeout)

    def run(self, command, timeout=120):
        """Run one command at a shell whose prompt was set to 'PKR> ' and
        return its exit status."""
        self.sendline(command + "; echo PKRSTATUS=$?=")
        self.expect(rb"PKRSTATUS=(\d+)=", timeout=timeout)
        status = int(self.child.match.group(1))
        self.shell_prompt()
        return status

    def must(self, command, timeout=120):
        status = self.run(command, timeout=timeout)
        if status != 0:
            raise GuestError(f"{self.name}: `{command}` exited {status}; see {self.log_path}")

    def output(self, command, timeout=120):
        """Like run, and return (exit status, what the command printed) with
        the terminal's carriage returns taken out. The start marker is typed
        with quotes inside it, so that the guest's echo of the typed line
        does not match it."""
        self.sendline("echo PKR''OUT; " + command + "; echo PKRSTATUS=$?=")
        self.expect(rb"PKROUT\r*\n", timeout=timeout)
        self.expect(rb"PKRSTATUS=(\d+)=", timeout=timeout)
        status = int(self.child.match.group(1))
        text = self.child.before.decode("utf-8", "replace").replace("\r", "")
        self.shell_prompt(timeout)
        return status, text


def fail(message):
    print(f"{os.path.basename(sys.argv[0])}: {message}", file=sys.stderr)
    sys.exit(1)
