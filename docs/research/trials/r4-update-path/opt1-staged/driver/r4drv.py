#!/usr/bin/env python3
# Test driver for trial r4-staged (R4 option 1). Working test tooling, not
# part of any release. Built on the trials' pkrsession.Session: it boots the
# trial image (or a qcow2 layer over it) with the passphrase, can watch the
# console for "pukara-update:" markers during early boot, can cut the power
# at a marker (QEMU stopped by SIGTERM: it flushes what it already received
# from the guest, the guest's memory is lost), and records a timeline.
#
# Run every program that uses it under vmslot, with PUKARA_BUILD set to the
# trial's build directory (. build/trials/r4-staged/env.sh).

import os
import re
import shutil
import signal
import subprocess
import sys
import time

import pexpect

sys.path.insert(0, "build/trials/bin")
import pkrsession  # noqa: E402

bt = pkrsession.bt
guest = pkrsession.guest

MARK = re.compile(rb"pukara-update: ([^\r\n]*)\r*\n")
BUILD = os.environ["PUKARA_BUILD"]
WORK = os.path.join(BUILD, "work", "r4")


def layer(path, backing):
    """A new qcow2 layer at path over backing (removed first if it exists)."""
    if os.path.exists(path):
        os.remove(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b",
                    os.path.abspath(backing), path], check=True)
    return path


def in_disk(path, files):
    """A raw tar disk with files ({name: host path}); the guest unpacks it."""
    guest.tar_to_disk(path, files, size_mb=16)
    return (path, "raw", True)


class Machine(pkrsession.Session):
    """One test machine: a qcow2 layer, booted as often as a test needs."""

    def __init__(self, label, overlay, extra_disks=None, memory="3G", smp=2, timeout_scale=3.0):
        super().__init__(label=label, memory=memory, smp=smp, timeout_scale=timeout_scale,
                         extra_disks=extra_disks or [])
        self.run.overlay = overlay
        self.boots = 0
        self.timeline = []      # one dict per boot
        self.markers = []       # pukara-update lines of the latest boot

    def boot_watch(self, kill_at=None, kill_delay=0.0, single_user=False):
        """Power on and boot. Returns 'login', 'single-user', 'ddb',
        'rebooted' (the guest rebooted: QEMU runs with -no-reboot and exits),
        or 'killed' (power cut at the first marker line matching kill_at).
        With 'login' the root shell is ready (self.sh)."""
        self.boots += 1
        name = f"{self.label}-b{self.boots}" + ("-s" if single_user else "")
        vm = self._guest(name)
        self.vm, self.shell, self.markers = vm, None, []
        t = {"boot": self.boots, "console": vm.log_path}
        started = time.time()
        vm.start()
        run = self.run
        asked = prompts = 0
        while True:
            index = vm.expect([bt.PASSPHRASE, rb"boot> ", bt.BOOTING, rb"(?i)incorrect passphrase", bt.REFUSED],
                              timeout=run.t(900))
            if index == 0:
                if asked:
                    raise guest.GuestError("the boot loader asked for the passphrase twice")
                asked = 1
                t["passphrase"] = round(time.time() - started, 1)
                vm.send_secret(run.passphrase + "\r")
            elif index == 1:
                prompts += 1
                if prompts > 1:
                    raise guest.GuestError("the boot loader came back to its prompt")
                if single_user:
                    vm.sendline("boot -s")
            elif index == 2:
                t["kernel"] = round(time.time() - started, 1)
                break
            elif index == 3:
                raise guest.GuestError("the boot loader did not take the passphrase")
            else:
                raise guest.GuestError(f"Secure Boot refused the loader: {vm.child.match.group(1)!r}")
        kill_re = re.compile(kill_at.encode() if isinstance(kill_at, str) else kill_at) if kill_at else None
        outcome = None
        while outcome is None:
            try:
                index = vm.expect([MARK, bt.LOGIN, bt.SINGLE_USER, bt.DDB], timeout=run.t(1800))
            except guest.GuestEnded as error:
                if error.reason is not None:
                    raise
                index = 4   # QEMU exited normally: -no-reboot ends a guest's reboot
            now = round(time.time() - started, 1)
            if index == 0:
                line = bt.clean(vm.child.match.group(1)).strip()
                self.markers.append((now, line))
                t.setdefault("first_marker", now)
                if kill_re and kill_re.search(line.encode()):
                    if kill_delay:
                        time.sleep(kill_delay)
                    self.cut_power()
                    t["killed_at"] = line
                    outcome = "killed"
            elif index == 1:
                outcome = "login"
            elif index == 2:
                outcome = "single-user"
            elif index == 3:
                outcome = "ddb"
            else:
                outcome = "rebooted"
                if getattr(vm, "log", None):
                    vm.log.close()
            t["end"] = now
        t["outcome"] = outcome
        t["markers"] = list(self.markers)
        self.timeline.append(t)
        if outcome == "login":
            bt.login(run, vm)
            self.shell = bt.Shell(run, vm)
            t["shell"] = round(time.time() - started, 1)
        elif outcome == "single-user":
            vm.sendline("")
            vm.expect(rb"# ", timeout=run.t(120))
            vm.sendline("set +o emacs +o vi; PS1='PKR''> '; export TERM=vt220")
            vm.shell_prompt(run.t(120))
            self.shell = bt.Shell(run, vm)
        return outcome

    def cut_power(self):
        """Stop QEMU now: SIGTERM makes it stop the guest at once and exit."""
        pid = self.vm.child.pid
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            self.vm.child.expect(pexpect.EOF, timeout=120)
        except Exception:
            pass
        try:
            self.vm.child.close()
        except Exception:
            pass
        if getattr(self.vm, "log", None):
            self.vm.log.close()

    def sh(self, command, timeout=600):
        # The serial console drops a typed line much longer than 255 bytes:
        # a long command is written to a file in short pieces, then run.
        if len(command) > 180:
            self.shell.out("rm -f /tmp/pkr-cmd.sh", timeout=60)
            for i in range(0, len(command), 120):
                part = command[i:i + 120].replace("'", "'\\''")
                self.shell.out(f"print -rn -- '{part}' >>/tmp/pkr-cmd.sh", timeout=60)
            command = "sh /tmp/pkr-cmd.sh"
        return self.shell.out(command, timeout=timeout)

    def must(self, command, timeout=600):
        status, text = self.sh(command, timeout)
        if status != 0:
            raise guest.GuestError(f"`{command}` exited {status}: {text[-400:]}")
        return text

    def unpack_in(self):
        """Unpack the tar disk (the second virtio disk) into /tmp/pkr-in."""
        names = pkrsession._disk_names(self)
        if len(names) < 2:
            raise guest.GuestError(f"no in disk among {names}")
        return self.must(f"rm -rf /tmp/pkr-in && mkdir -p /tmp/pkr-in && tar xf /dev/r{names[1]}c -C /tmp/pkr-in"
                         " && ls -l /tmp/pkr-in")


class Log:
    """Evidence log: what ran and what it printed, in a file and on stdout."""

    def __init__(self, path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        self.path = path
        self.handle = open(path, "a")

    def __call__(self, text):
        line = text if text.endswith("\n") else text + "\n"
        self.handle.write(line)
        self.handle.flush()
        sys.stdout.write(line)
        sys.stdout.flush()

    def cmd(self, machine, command, timeout=600):
        status, text = machine.sh(command, timeout)
        self(f"$ {command}\n{text}\n[exit {status}]")
        return status, text


def stamp():
    return time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
