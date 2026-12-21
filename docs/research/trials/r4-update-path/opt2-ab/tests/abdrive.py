#!/usr/bin/env python3
# Multi-boot test driver for the R4 update-path trials (options 2 and 3).
#
# Boots one disk several times in a row, so that a test can stage
# something, reboot, and look again:
#   - the trial's own image (persist=True: changes are kept), or
#   - a throwaway qcow2 layer over it (the default), or a named layer;
# types an optional line at the boot loader's prompt (for example
# "boot sr0j:/bsd"); runs shell commands as root and keeps a transcript;
# hands files in on a raw tar disk and out on a FAT disk; and can cut the
# power (SIGKILL to QEMU) when a console line appears or on demand.
#
# Built on the shared harness build/trials/bin/pkrsession.py and on the
# alpha's boot-test.py and guest.py. Run every script that uses it under
# vmslot. Working tool of a trial, not part of the release.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import os
import re
import signal
import subprocess
import sys
import time

HARNESS = "build/trials/bin"
sys.path.insert(0, HARNESS)
import pkrsession as P  # noqa: E402

bt, guest = P.bt, P.guest
GuestError, GuestEnded = guest.GuestError, guest.GuestEnded


class Machine:
    def __init__(self, label, persist=False, layer=None, memory="3G", smp=2, scale=3.0):
        self.label = re.sub(r"[^A-Za-z0-9_.-]", "-", label)
        self.stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
        self.work = os.path.join(P.BUILD, "work", "abdrive", f"{self.label}-{self.stamp}")
        os.makedirs(self.work, exist_ok=True)
        if persist:
            self.disk = bt.IMAGE
        else:
            self.disk = layer or os.path.join(self.work, "layer.qcow2")
            if not os.path.exists(self.disk):
                subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b",
                                bt.IMAGE, self.disk], check=True)
        self.memory, self.smp, self.scale = memory, smp, scale
        self.in_disk = self.out_disk = None
        self.log_path = os.path.join(P.BUILD, "logs", f"abdrive-{self.label}-{self.stamp}.txt")
        os.makedirs(os.path.dirname(self.log_path), exist_ok=True)
        self.log = open(self.log_path, "w", buffering=1)
        self.n = 0
        self.s = None
        self.vm = None
        self.consoles = []
        self.say(f"disk {self.disk}; transcript {self.log_path}")

    # ---- bookkeeping -----------------------------------------------------
    def say(self, text):
        line = f"[{time.strftime('%H:%M:%S', time.gmtime())}Z] {text}"
        print(line, flush=True)
        self.log.write(line + "\n")

    def t(self, seconds):
        return seconds * self.scale

    # ---- disks -------------------------------------------------------------
    def files_in(self, files, size_mb=64):
        """files: {name in the archive: host path}. They reach the guest in
        /tmp/pkr-in after unpack_in() at each boot."""
        self.in_disk = os.path.join(self.work, f"in-{len(os.listdir(self.work))}.img")
        guest.tar_to_disk(self.in_disk, files, size_mb=size_mb)

    def out(self, size_mb=64):
        self.out_disk = os.path.join(self.work, "out.img")
        guest.blank_disk(self.out_disk, size_mb)
        fat = ["-F"] if size_mb >= 256 else []
        subprocess.run(["mformat", "-i", self.out_disk, "-T", str(size_mb * 2048), "-h", "64", "-s", "32"]
                       + fat + ["-v", "PKROUT", "::"], check=True, capture_output=True)

    def fetch_out(self, dest):
        os.makedirs(dest, exist_ok=True)
        got = subprocess.run(["mcopy", "-s", "-n", "-o", "-i", self.out_disk, "::*", dest + "/"],
                             capture_output=True, text=True)
        self.say(f"out disk copied into {dest}: {sorted(os.listdir(dest))} {got.stderr.strip()[-200:]}")

    def _extra(self):
        disks = []
        if self.in_disk:
            disks.append((self.in_disk, "raw", True))
        if self.out_disk:
            disks.append((self.out_disk, "raw", False))
        return disks

    # ---- power -------------------------------------------------------------
    def start(self, single_user=False, loader=None):
        """Power on, give the passphrase, answer the loader's prompt. Returns
        what the loader said it boots ('sr0a:/bsd'), or raises."""
        # Harness fix (trial only): a guest left running (a run_to that ended
        # at login) still holds the disk's write lock; power it off first.
        if self.vm is not None and self.vm.child is not None and self.vm.child.isalive():
            self.off()
        self.n += 1
        s = P.Session(label=f"{self.label}-{self.n}", memory=self.memory, smp=self.smp,
                      timeout_scale=self.scale, extra_disks=self._extra())
        s.run.overlay = self.disk
        vm = s._guest(f"{self.label}-{self.n}" + ("-s" if single_user else ""))
        s.vm = vm
        self.s, self.vm = s, vm
        self.consoles.append(vm.log_path)
        self.started = time.time()
        vm.start()
        asked = prompts = 0
        while True:
            i = vm.expect([bt.PASSPHRASE, rb"boot> ", bt.BOOTING, rb"(?i)incorrect passphrase", bt.REFUSED],
                          timeout=self.t(900))
            if i == 0:
                if asked:
                    raise GuestError("the boot loader asked for the passphrase twice")
                asked = 1
                vm.send_secret(s.run.passphrase + "\r")
            elif i == 1:
                prompts += 1
                if prompts > 1:
                    raise GuestError("the boot loader came back to its prompt")
                if loader:
                    vm.sendline(loader)
                elif single_user:
                    vm.sendline("boot -s")
            elif i == 2:
                booting = bt.clean(vm.child.match.group(1))
                break
            elif i == 3:
                raise GuestError("the boot loader did not take the passphrase")
            else:
                raise GuestError(f"Secure Boot refused: {bt.clean(vm.child.match.group(1))!r}")
        self.say(f"boot {self.n}: loader boots {booting}; console {vm.log_path}")
        return booting

    def expect(self, patterns, timeout=900):
        """Wait for one of `patterns` (bytes regexes) on the console. Returns
        (index, matched text). A guest that ends (reboot under -no-reboot,
        or halt) gives index -1."""
        try:
            i = self.vm.expect(list(patterns), timeout=self.t(timeout))
        except GuestEnded as error:
            self.say(f"QEMU ended: {error.reason or 'normally (the guest rebooted or halted)'}")
            return -1, ""
        text = bt.clean(self.vm.child.match.group(0))
        return i, text

    def root_line(self):
        i, text = self.expect([rb"root on [^\r\n]+", bt.DDB, rb"panic: [^\r\n]+"], timeout=900)
        self.say(f"boot {self.n}: {text.strip()}")
        return text.strip() if i == 0 else None

    def shell(self, single_user=False, timeout=1800):
        """After start(): wait for login (or the single-user prompt) and get a
        root shell whose prompt is 'PKR> '."""
        vm, run = self.vm, self.s.run
        if single_user:
            i = vm.expect([bt.SINGLE_USER, bt.LOGIN, bt.DDB, bt.NO_ROOT], timeout=self.t(timeout))
            if i != 0:
                raise GuestError("expected the single-user prompt")
            vm.sendline("")
            vm.expect(rb"# ", timeout=self.t(120))
            vm.sendline("set +o emacs +o vi; PS1='PKR''> '; export TERM=vt220")
            vm.shell_prompt(self.t(120))
            self.s.shell = bt.Shell(run, vm)
            self.sh("fsck -p 2>&1 | tail -3; mount -uw / && mount -a; mount", timeout=900)
        else:
            i = vm.expect([bt.LOGIN, bt.DDB, bt.SINGLE_USER, bt.NO_ROOT], timeout=self.t(timeout))
            if i:
                raise GuestError("the boot stopped short of login:")
            bt.login(run, vm)
            self.s.shell = bt.Shell(run, vm)
        self.say(f"boot {self.n}: shell after {time.time() - self.started:.0f} s")
        if self.in_disk:
            self.unpack_in()
        if self.out_disk:
            self.mount_out()

    def boot(self, single_user=False, loader=None):
        booting = self.start(single_user, loader)
        root = self.root_line()
        self.shell(single_user)
        return booting, root

    def run_to(self, loader=None, cut_at=None, cut_delay=0.0, timeout=2400):
        """Power on and follow the boot: collect every 'pukara-ab:' and
        'pukara:' console line; end at login (logged in: returns 'login'),
        when QEMU exits by itself (the guest rebooted: 'ended'), or cut the
        power cut_delay seconds after a line matching cut_at ('cut').
        Returns (outcome, lines, seconds from power-on)."""
        self.start(loader=loader)
        lines, cut_re = [], re.compile(cut_at.encode()) if cut_at else None
        while True:
            i, text = self.expect([bt.LOGIN, rb"pukara(?:-ab)?: [^\r\n]*\r*\n", rb"root on [^\r\n]+",
                                   bt.DDB, rb"panic: [^\r\n]+"], timeout=timeout)
            if i == -1:
                return "ended", lines, time.time() - self.started
            if i in (1, 2):
                line = text.strip()
                lines.append(line)
                self.say(f"boot {self.n}: {line}")
                if cut_re and cut_re.search(line.encode()):
                    time.sleep(cut_delay)
                    self.cut(f"{cut_delay:.0f} s after {line!r}")
                    return "cut", lines, time.time() - self.started
                continue
            if i == 0:
                seconds = time.time() - self.started
                bt.login(self.s.run, self.vm)
                self.s.shell = bt.Shell(self.s.run, self.vm)
                self.say(f"boot {self.n}: login after {seconds:.0f} s")
                if self.in_disk:
                    self.unpack_in()
                if self.out_disk:
                    self.mount_out()
                return "login", lines, seconds
            self.say(f"boot {self.n}: STOPPED: {text.strip()}")
            return "stopped", lines, time.time() - self.started

    def cut_after(self, command, pattern, delay=0.0, timeout=1800):
        """Type command, wait for pattern in its output, wait delay seconds,
        cut the power. True if the pattern came."""
        self.send(command)
        i, text = self.expect([pattern.encode() if isinstance(pattern, str) else pattern], timeout=timeout)
        if i != 0:
            return False
        time.sleep(delay)
        self.cut(f"{delay:.0f} s after {text.strip()[:80]!r} of {command!r}")
        return True

    def _disk(self, index):
        names = P._disk_names(self.s)
        return names[index]

    def unpack_in(self):
        dev = self._disk(1)
        self.sh(f"rm -rf /tmp/pkr-in && mkdir -p /tmp/pkr-in && tar xf /dev/r{dev}c -C /tmp/pkr-in && ls /tmp/pkr-in")
        # Harness fix (trial only): tar_to_disk stores every file as uid/gid 0,
        # so a bundle's files/ would differ from its own signed specs in owner
        # alone. Give them the owners their specs name, as a real archive would.
        self.sh("for b in /tmp/pkr-in/in/*/; do [ -d $b/files ] || continue; "
                "for s in root:. etc:etc usr:usr; do n=${s%%:*}; d=$b/files/${s#*:}; "
                "[ -f $b/$n.spec.sig ] && [ -d $d ] && tail -n +3 $b/$n.spec.sig | mtree -U -e -p $d >/dev/null 2>&1; "
                "done; done; echo owners-from-specs done", timeout=300)

    def mount_out(self):
        dev = self._disk(2 if self.in_disk else 1)
        st, txt = self.sh(f"mkdir -p /mnt/pkr-out && mount -t msdos /dev/{dev}c /mnt/pkr-out && echo PKR-OUT-MOUNTED")
        if "PKR-OUT-MOUNTED" not in txt:
            raise GuestError("could not mount the out disk")

    def sh(self, command, timeout=120, quiet=False):
        status, text = self.s.shell.out(command, timeout=timeout)
        self.log.write(f"$ {command}\n{text}\n[exit {status}]\n")
        if not quiet:
            print(f"$ {command}\n{text}\n[exit {status}]", flush=True)
        return status, text

    def send(self, command):
        """Type a command without waiting for it (for power cuts)."""
        self.log.write(f"$ {command}   (sent, not waited for)\n")
        self.vm.sendline(command)

    def off(self):
        if self.out_disk and self.s and self.s.shell:
            try:
                self.sh("sync; umount /mnt/pkr-out", timeout=300, quiet=True)
            except GuestError:
                pass
        if self.s:
            self.s.poweroff()
        self.say(f"boot {self.n}: powered off")

    def cut(self, why=""):
        """Power cut: SIGKILL to QEMU, nothing flushed by the guest."""
        vm = self.vm
        if vm and vm.child is not None and vm.child.isalive():
            os.kill(vm.child.pid, signal.SIGKILL)
            try:
                vm.child.wait()
            except Exception:
                pass
        if getattr(vm, "log", None):
            vm.log.close()
        self.say(f"boot {self.n}: POWER CUT {why}")

    def wait_end(self, timeout=900):
        """Wait for the guest to end by itself (reboot under -no-reboot)."""
        try:
            self.vm.wait_exit(self.t(timeout))
            self.say(f"boot {self.n}: the guest ended by itself")
            return True
        except GuestError:
            return False

    def close(self):
        self.say("done")
        self.log.close()


def tree(prefix, directory):
    """{prefix/relative path: host path} for every file under directory."""
    files = {}
    for top, dirs, names in os.walk(directory):
        dirs.sort()
        for n in sorted(names):
            full = os.path.join(top, n)
            files[os.path.join(prefix, os.path.relpath(full, directory))] = full
    return files


# Shell names used by the tests.
K = "/usr/pukara/bin/pukara-kctl"
AB = "/usr/pukara/bin/pkr-ab"
LIST_OK = ("signify -V -q -p /etc/signify/pukara-test-release.pub -x /etc/pukara/vexec.manifest.sig "
           "-m /etc/pukara/vexec.manifest && echo the-list-verifies")
STATE = ("sysctl kern.securelevel; sysctl -n kern.version | sed -n 2p; grep sequence /etc/pukara/release; "
         f"{K} vexec-status; mount | sed -n 1,2p")
