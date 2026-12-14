#!/usr/bin/env python3
# The acceptance test of the alpha pass ("Done means" in
# docs/plans/alpha-pass.md): it builds nothing, boots the image under QEMU,
# runs the checks over the serial console and gives every step PASS, FAIL
# or SKIP. A SKIP always says why; a step that did not run is never a PASS.
#
#   boot-test.sh [--keep] [--only STEP[,STEP]] [--timeout-scale N]
#
# The steps, in the order they run:
#   preflight                     host tools and input files
#   secure-boot-refuses-unsigned  A7: with Secure Boot on, the firmware refuses
#                                 OpenBSD's unsigned loader and starts our
#                                 signed one (needs no image)
#   boot                          A7, A8: unlock the root volume at the boot
#                                 loader, boot /bsd, log in as root
#   kernel-identity               goal 1: the kernel says PukaraBSD; /bsd is ours
#   installer-verified            A3: the installer kept our signed list
#   defaults                      A8: no sshd; root on a CRYPTO volume
#   gate:NAME                     A4: /usr/pukara/libexec/NAME.sh, one step each
#   vexec                         A6: load-time verification is enforced
#   cells                         A5: cells-test.sh
#   prototype:CRATE               A5: the crate's smoke.sh, one step each
#   shutdown                      halt -p ends QEMU
#   base-kernel-fallback          /bsd.base boots, has no prototype in it, and rc
#                                 stops it in single-user mode (fail closed)
#   etc-fail-closed               CV: a file of /etc changed from /bsd.base's
#                                 shell stops the next boot of /bsd, which names it
#   vexec-fail-closed             CM: each other failure of rc.vexec stops /bsd in
#                                 single-user mode with its own message; then /bsd
#                                 boots to login: again; GM: / cleared from the
#                                 last /bsd.base shell is immutable again after it
#   kernel-log-rotation           GP: a record of refusals over 1 MiB is moved
#                                 aside at the next boot, immutable, and a new
#                                 append-only one takes refusals
#   cell-model-replay             GV: runs of the cell model are played against
#                                 the kernel, which must answer as the model
#                                 does; runs of a changed model must differ
# --only takes these names, and "gates" or "prototypes" for all of a kind. A
# step that needs the logged-in guest brings boot and shutdown with it.
#
# Inputs, made by other scripts and only read here: build/images/pukara.qcow2,
# pukara-vars.fd, pukara-secrets/{passphrase,root-password} and
# pukara-image.txt (make-image.py); build/release/ (make-release.py); and
# build/test-keys/OVMF_VARS.secboot.fd (make-test-keys.sh), which step 2 uses
# while there is no image. The guest runs on a copy-on-write layer over the
# image and on a copy of its firmware variables, both in
# build/work/boot-test/RUN/, which is deleted at the end unless --keep.
#
# Output: the table on stdout; the table and every command with what it
# printed in build/logs/boot-test-RUN.txt; each guest's serial console in
# build/logs/boot-test-RUN-GUEST.console.log, kept because a failure cannot
# be understood without it. The passphrase and the root password are in none
# of them: they go to the guest through Guest.send_secret, which logs
# nothing, and only at prompts that do not echo.
#
# QEMU's multi-threaded emulation has been seen to abort by itself (failed
# assertions while a guest probes its virtio disks). A boot during which
# QEMU dies is tried once more, and the step says so; a second death fails
# the step, with QEMU's complaint as the reason.
#
# A step passes only if every check in it ran and passed. A negative check
# (something is refused, absent or not running) has a positive control
# beside it: the same check succeeding where it should, so that the refusal
# is known to come from the rule under test. A refusal is checked by its
# outcome (the error, the kernel's count and log), not by an exit status
# alone. A script run in the guest that prints a line starting with "skip"
# makes its step a SKIP, not a PASS: a check in it did not run.
#
# Exit status: 1 if a step failed; else 2 if the image or its secrets are
# missing and a selected step needed them; else 3 if a step was skipped (in a
# run with --only, a step that was not selected does not count); else 0, and
# only then did every step run and pass (130 if interrupted).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import time
import traceback

import guest
from guest import GuestEnded, GuestError


def conf(path):
    """key=value lines; # starts a comment. A missing file gives {}."""
    values = {}
    if os.path.isfile(path):
        with open(path, encoding="utf-8", errors="replace") as handle:
            for line in handle:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, _, value = line.partition("=")
                    values[key.strip()] = value.strip()
    return values


REL = conf(os.path.join(guest.ROOT, "upstream", "release"))
RELEASE = os.path.join(guest.BUILD, "release")
SETS = os.path.join(RELEASE, REL.get("OPENBSD_RELEASE", "8.0"), REL.get("OPENBSD_ARCH", "amd64"))
SUMMARY = os.path.join(RELEASE, "report", "summary.txt")
LOADER_SIGNED = os.path.join(RELEASE, "efi", "BOOTX64.EFI")
LOADER_UNSIGNED = os.path.join(RELEASE, "efi", "BOOTX64.unsigned.EFI")
IMAGE = os.path.join(guest.IMAGES, "pukara.qcow2")
IMAGE_VARS = os.path.join(guest.IMAGES, "pukara-vars.fd")
IMAGE_FACTS = os.path.join(guest.IMAGES, "pukara-image.txt")
SECRETS = os.path.join(guest.IMAGES, "pukara-secrets")
TEST_KEYS = os.path.join(guest.BUILD, "test-keys")
TEST_VARS = os.path.join(TEST_KEYS, "OVMF_VARS.secboot.fd")
NO_IMAGE = "no image: run scripts/alpha/make-image.py"

# Gates every image carries, and one that is still being added to it.
GATES = ("check-listening", "check-setuid", "check-sysctl")
NEW_GATES = ("check-immutable",)
# Each prototype crate with a smoke test, and the program it tests.
CRATES = {"broker": "pukara-broker", "egress-proxy": "pukara-egress", "snapstore": "pukara-snap"}
KCTL = "/usr/pukara/bin/pukara-kctl"
TESTS = "/usr/pukara/share/tests"
# The port of check-listening's control (a listener on 127.0.0.1).
LISTEN_PORT = 2999

FIXED = ("preflight", "secure-boot-refuses-unsigned", "boot", "kernel-identity",
         "installer-verified", "defaults", "vexec", "cells", "shutdown", "base-kernel-fallback",
         "etc-fail-closed", "vexec-fail-closed", "kernel-log-rotation", "cell-model-replay")
GROUPS = {"gates": "gate:", "prototypes": "prototype:"}
NEEDS_NO_IMAGE = ("preflight", "secure-boot-refuses-unsigned")

# A line in which OVMF gives up on a boot option, e.g.
# BdsDxe: failed to load Boot0001 "UEFI Misc Device" from ...: Access Denied
REFUSED = re.compile(rb"([^\r\n]*(?:Access Denied|Security Violation|failed to load)[^\r\n]*)\r*\n")
# OpenBSD's boot loader: its banner, its prompt, its unlock prompt (libsa
# softraid.c prints "Passphrase: "), and the line where it starts a kernel.
LOADER = re.compile(rb">> OpenBSD|boot> ")
PASSPHRASE = re.compile(rb"(?i)passphrase:")
BOOTING = re.compile(rb"booting (\S+): ")
# getty's prompt, and login's own after a refusal, but not the "Last login:"
# line that follows a successful login.
LOGIN = re.compile(rb"(?<!Last )login: ")
# Where a boot stops for good before login:, so that the wait for login:
# ends at once: the kernel's debugger after a panic or a trap ("ddb>" on
# one processor), the single-user shell rc falls back to, and the kernel's
# question when it finds no root file system.
DDB = re.compile(rb"ddb(?:\{\d+\})?> ")
SINGLE_USER = re.compile(rb"Enter pathname of shell or RETURN for sh: ")
NO_ROOT = re.compile(rb"root device: ")
HEX64 = re.compile(r"\b[0-9a-f]{64}\b")

PASS, FAIL, SKIP = "PASS", "FAIL", "SKIP"
# The one reason a step may be skipped without failing the run, and only in
# a run with --only.
NOT_SELECTED = "not selected (--only)"


def say(message):
    print(f"boot-test: {message}", flush=True)


def rel(path):
    """A path under the repository as it is typed from the top of it."""
    relative = os.path.relpath(path, guest.ROOT)
    return path if relative.startswith("..") else relative


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def clean(data):
    """Console bytes as plain text: no carriage returns, no terminal escapes,
    no spinner (a character and a backspace, as the boot loader draws it)."""
    if isinstance(data, bytes):
        data = data.decode("utf-8", "replace")
    data = re.sub(r"\x1b\[[0-9;=?]*[A-Za-z]", "", data)
    while "\x08" in data:
        shorter = re.sub(r"[^\n\x08]\x08", "", data)
        if shorter == data:
            break
        data = shorter
    return data.replace("\r", "")


def last_line(text):
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    return lines[-1] if lines else "(no output)"


def hex64(text):
    found = HEX64.findall(text)
    return found[-1] if found else None


def number(text):
    found = re.search(r"\d+", text)
    return int(found.group(0)) if found else None


def short(value):
    return value[:16] + "..." if value else "unknown"


def since(started):
    return int(time.time() - started)


def is_verdict(line):
    """Whether OVMF's line says Secure Boot stopped the loader, as opposed
    to, say, a boot entry whose file is not there ("Not Found")."""
    return "Access Denied" in line or "Security Violation" in line


def kernel_stopped(data):
    """If console output shows the kernel stopped in its debugger, the line
    that says why (the panic, else the trap); else None."""
    if not DDB.search(data if isinstance(data, bytes) else data.encode()):
        return None
    lines = [line.strip() for line in clean(data).splitlines()]
    for pattern in (r"^panic: ", r"^kernel: .*trap", r"^Stopped at"):
        found = [line for line in lines if re.search(pattern, line)]
        if found:
            return found[-1]
    return "the kernel stopped in its debugger (ddb)"


def read_secret(path):
    """The first line of a secret file, or None if there is none."""
    try:
        with open(path, encoding="utf-8") as handle:
            line = handle.readline().rstrip("\r\n")
    except (OSError, UnicodeDecodeError):
        return None
    return line or None


def console_tail(path, count=40):
    try:
        with open(path, "rb") as handle:
            data = handle.read()
    except OSError:
        return ""
    lines = [line for line in clean(data).splitlines() if line.strip()]
    return f"last lines of {rel(path)}:\n" + "\n".join(lines[-count:])


def step_order(gates, crates):
    return (["preflight", "secure-boot-refuses-unsigned", "boot", "kernel-identity",
             "installer-verified", "defaults"] + [f"gate:{g}" for g in gates]
            + ["vexec", "cells"] + [f"prototype:{c}" for c in crates]
            + ["shutdown", "base-kernel-fallback", "etc-fail-closed", "vexec-fail-closed",
               "kernel-log-rotation", "cell-model-replay"])


def session_names(run, first):
    """The steps of the one logged-in session, from `first` to shutdown."""
    order = run.order()
    return order[order.index(first):order.index("shutdown") + 1]


class Report:
    """The result of every step and what its commands printed. Every text
    passes through scrub(), which takes out any secret."""

    def __init__(self, scrub):
        self.rows, self.details, self.current = [], {}, None
        self.scrub = scrub

    def begin(self, step):
        self.current = step

    def add(self, step, result, note, detail=""):
        if result == SKIP and not note:
            note = "(no reason recorded)"
        # Scrubbed before the spaces are collapsed: a secret may hold spaces.
        note = " ".join(self.scrub(str(note)).split())
        self.rows.append((step, result, note))
        if detail and detail.strip():
            self.details[step] = self.scrub(detail.strip("\n"))
        say(f"{result}  {step}: {note}")

    def has(self, step):
        return any(row[0] == step for row in self.rows)

    def failed(self):
        return any(row[1] == FAIL for row in self.rows)

    def skipped(self, partial):
        """The steps skipped for a reason that must fail the run: any SKIP in
        a full run; in a partial run (--only), any but "not selected"."""
        return [row[0] for row in self.rows
                if row[1] == SKIP and not (partial and row[2] == NOT_SELECTED)]


class Run:
    """What one run of the test knows, and where it keeps its files."""

    def __init__(self, args):
        self.args = args
        self.only = args.only
        self.stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
        self.work = os.path.join(guest.WORK, "boot-test", self.stamp)
        self.summary = os.path.join(guest.LOGS, f"boot-test-{self.stamp}.txt")
        self.overlay = os.path.join(self.work, "pukara.qcow2")
        self.secrets = []
        self.report = Report(self.scrub)
        self.guests, self.consoles = [], []
        self.boot_log = None            # console of the latest boot of the image
        self.error_step = None
        # Filled by preflight.
        self.tools_ok = True
        self.missing = []
        self.passphrase = self.password = None
        self.kernel_sha256 = self.base_kernel_sha256 = self.release_sha256 = None
        self.release_changed = False
        self.one_kernel = False
        self.memory, self.smp = "4G", 4
        # Filled once the guest is up.
        self.found_gates, self.found_crates = [], []

    def t(self, seconds):
        return seconds * self.args.timeout_scale

    def selected(self, step):
        if not self.only:
            return True
        return step in self.only or any(
            step.startswith(prefix) and group in self.only for group, prefix in GROUPS.items())

    def scrub(self, text):
        for secret in self.secrets:
            if len(secret) >= 4:
                text = text.replace(secret, "<secret>")
        return text

    def guest(self, label, disks, **options):
        # stdio_signals=False: resync's Ctrl-C must reach the guest's shell,
        # not end QEMU.
        vm = guest.Guest(f"boot-test-{self.stamp}-{label}", disks, stdio_signals=False, **options)
        self.guests.append(vm)
        self.consoles.append(vm.log_path)
        return vm

    def named(self, prefix):
        return {name[len(prefix):] for name in self.only if name.startswith(prefix)}

    def gates(self):
        return sorted(set(GATES) | set(NEW_GATES) | set(self.found_gates) | self.named("gate:"))

    def crates(self):
        return sorted(set(CRATES) | set(self.found_crates) | self.named("prototype:"))

    def order(self):
        return step_order(self.gates(), self.crates())

    def needs_image(self):
        return any(self.selected(step) for step in self.order() if step not in NEEDS_NO_IMAGE)


class Shell:
    """The root shell of a booted guest. Keeps every command with what it
    printed, for the step's details."""

    def __init__(self, run, vm):
        self.run, self.vm, self.lines = run, vm, []

    def out(self, command, timeout=300):
        seconds = self.run.t(timeout)
        try:
            status, text = self.vm.output(command, timeout=seconds)
        except GuestEnded as error:
            self.lines.append(f"$ {command}\n[QEMU ended: {error}]")
            raise
        except GuestError:
            self.lines.append(f"$ {command}\n[no answer in {seconds:.0f} s]")
            raise GuestError(f"`{command}` gave no answer in {seconds:.0f} s; "
                             f"see {rel(self.vm.log_path)}") from None
        text = clean(text).strip("\n")
        self.lines.append(f"$ {command}\n" + (text + "\n" if text else "") + f"[exit {status}]")
        return status, text

    def note(self, text):
        if text:
            self.lines.append(text)

    def take(self):
        text, self.lines = "\n".join(self.lines), []
        return text


class Checks:
    """The parts of one step. It passes only if every part ran and passed;
    a part that could not run makes it a SKIP, unless another part failed."""

    def __init__(self, shell=None):
        self.shell, self.parts = shell, []

    def add(self, result, text):
        self.parts.append((result, text))
        if self.shell:
            self.shell.note(f"[{result}] {text}")

    def ok(self, text):
        self.add(PASS, text)

    def bad(self, text):
        self.add(FAIL, text)

    def skip(self, text):
        self.add(SKIP, text)

    def check(self, good, text):
        self.add(PASS if good else FAIL, text)

    def outcome(self):
        if not self.parts:
            return SKIP, "nothing was checked"
        for result in (FAIL, SKIP):
            texts = [text for got, text in self.parts if got == result]
            if texts:
                return result, "; ".join(texts)
        return PASS, "; ".join(text for _, text in self.parts)


def twice(what, attempt):
    """attempt(suffix) once, and once more if QEMU itself died during it (see
    the top of this file). Returns (its result, "" or what happened the first
    time). A second death is a GuestError whose message is QEMU's complaint."""
    try:
        return attempt(""), ""
    except GuestEnded as error:
        if not error.reason:
            raise
        first = error.reason
    say(f"{what}: QEMU died ({first}); trying once more")
    try:
        return attempt("-retry"), f"retried once: QEMU died the first time ({first})"
    except GuestEnded as error:
        if not error.reason:
            raise
        raise GuestError(f"QEMU died twice: {error.reason} (the first time: {first})") from None


def compare_hash(checks, path, status, output, want, source):
    have = hex64(output)
    if status != 0 or not have:
        checks.bad(f"sha256 -q {path} failed: {last_line(output)}")
    elif not want:
        checks.skip(f"sha256 of {path} is {have}, but there is nothing to compare it with ({source})")
    elif have == want:
        checks.ok(f"sha256 of {path} is the expected {short(have)}")
    else:
        checks.bad(f"sha256 of {path} is {have}, not the expected {want} ({source})")


SKIP_LINE = re.compile(r"^\s*skip\b.*$", re.I | re.M)


def delegated(status, output):
    """The result of a script run in the guest: PASS only if it exited 0 and
    no line of its output says that a check was skipped."""
    if status != 0:
        return FAIL, f"exit {status}: {last_line(output)}"
    skipped = SKIP_LINE.search(output)
    if skipped:
        return SKIP, f"exit 0, but a check did not run: {skipped.group(0).strip()}"
    return PASS, f"exit 0: {last_line(output)}"


# ---- 1. preflight ------------------------------------------------------------

def release_summary():
    """The two kernel hashes in make-release.py's report/summary.txt."""
    found = {}
    if os.path.isfile(SUMMARY):
        with open(SUMMARY, encoding="utf-8", errors="replace") as handle:
            for line in handle:
                match = re.fullmatch(r"(kernel \(bsd\.mp\)|base kernel \(bsd\)): ([0-9a-f]{64})", line.strip())
                if match:
                    found["kernel" if match.group(1).startswith("kernel") else "base"] = match.group(2)
    return found


def expected_hash(facts, key, from_summary, label, notes):
    """The image's own record first (pukara-image.txt), then the release's."""
    value = facts.get(key, "").lower()
    if value and not HEX64.fullmatch(value):
        notes.append(f"{key} in pukara-image.txt is not a SHA-256 value: ignored")
        value = ""
    if value and from_summary and value != from_summary:
        notes.append(f"{label}: pukara-image.txt and report/summary.txt disagree; the image's value is used")
    return value or from_summary or None


def preflight(run):
    step = "preflight"
    run.report.begin(step)
    problems, missing_release, notes = [], [], []
    for tool in ("qemu-system-x86_64", "qemu-img", "mformat", "mmd", "mcopy"):
        if not shutil.which(tool):
            problems.append(f"{tool} not found")
    if not os.path.isfile(guest.OVMF_CODE_SECBOOT):
        problems.append(f"no Secure Boot firmware at {guest.OVMF_CODE_SECBOOT}")
    for tool in ("sbverify", "virt-fw-vars"):
        if not shutil.which(tool):
            notes.append(f"{tool} not found: step 2 shows less evidence")
    run.tools_ok = not problems

    for path in (IMAGE, IMAGE_VARS):
        if not os.path.isfile(path):
            run.missing.append(rel(path))
    for name in ("passphrase", "root-password"):
        path = os.path.join(SECRETS, name)
        secret = read_secret(path)
        if secret is None:
            run.missing.append(rel(path))
            continue
        mode = os.stat(path).st_mode & 0o777
        if mode & 0o077:
            notes.append(f"{rel(path)} has mode {mode:04o}, not 0600")
        run.secrets.append(secret)
        if name == "passphrase":
            run.passphrase = secret
        else:
            run.password = secret

    facts = conf(IMAGE_FACTS)
    if facts:
        notes.append(f"{rel(IMAGE_FACTS)}: " + ", ".join(f"{k}={v}" for k, v in sorted(facts.items())))
    elif os.path.isfile(IMAGE):
        notes.append(f"no {rel(IMAGE_FACTS)} (or no key in it): defaults and build/release/ are used")
    summary = release_summary()
    run.kernel_sha256 = expected_hash(facts, "kernel_sha256", summary.get("kernel"), "kernel (bsd.mp)", notes)
    run.base_kernel_sha256 = expected_hash(facts, "base_kernel_sha256", summary.get("base"),
                                           "base kernel (bsd)", notes)
    hash_list = os.path.join(SETS, "SHA256")
    for path in (hash_list, SUMMARY, LOADER_SIGNED, LOADER_UNSIGNED):
        if not os.path.isfile(path):
            missing_release.append(rel(path))
    if os.path.isfile(hash_list):
        run.release_sha256 = sha256_file(hash_list)
    signed_list = hash_list + ".sig"
    want = facts.get("release_sha256_sig", "").lower()
    if want and not HEX64.fullmatch(want):
        notes.append("release_sha256_sig in pukara-image.txt is not a SHA-256 value: not compared")
    elif want and os.path.isfile(signed_list):
        if sha256_file(signed_list) == want:
            notes.append("build/release/ is the release the image was made from (SHA256.sig matches)")
        else:
            run.release_changed = True
            notes.append("build/release/ is NOT the release the image was made from: the SHA-256 of "
                         "SHA256.sig differs from release_sha256_sig in pukara-image.txt")

    memory = facts.get("memory", "4G")
    if re.fullmatch(r"[1-9][0-9]*[MGmg]?", memory):
        run.memory = memory
    else:
        notes.append(f"memory={memory!r} in pukara-image.txt is not a size QEMU takes: 4G is used")
    smp = facts.get("smp", "4")
    if smp.isdigit() and 1 <= int(smp) <= 64:
        run.smp = int(smp)
    else:
        notes.append(f"smp={smp!r} in pukara-image.txt is not a processor count: 4 is used")

    # One kernel under two names: base-kernel-fallback then tests /bsd again.
    run.one_kernel = bool(run.kernel_sha256) and run.kernel_sha256 == run.base_kernel_sha256
    found = (f"guest {run.memory} and {run.smp} processors; expected kernel {short(run.kernel_sha256)}, "
             + ("base kernel the SAME file" if run.one_kernel else f"base kernel {short(run.base_kernel_sha256)}")
             + f", release list {short(run.release_sha256)}")
    detail = "\n".join(notes + [found, f"image: {rel(IMAGE)}", f"release: {rel(SETS)}"])
    if problems:
        run.report.add(step, FAIL, "; ".join(problems), detail)
    elif run.missing:
        run.report.add(step, SKIP, f"{NO_IMAGE} (missing: {', '.join(run.missing + missing_release)})", detail)
    elif missing_release:
        run.report.add(step, SKIP, f"missing: {', '.join(missing_release)}: the steps that need them say so",
                       detail)
    else:
        run.report.add(step, PASS, f"host tools, image, secrets and release present; {found}", detail)


# ---- 2. secure-boot-refuses-unsigned ---------------------------------------

def loader_disk(path, loader):
    """A raw disk that holds one FAT file system and nothing else, with
    `loader` at \\EFI\\BOOT\\BOOTX64.EFI, where firmware looks on a disk it
    has no boot entry for. OVMF takes a disk without a partition table as a
    "UEFI Misc Device". mtools only: there is no mkfs.fat here."""
    if os.path.exists(path):
        os.remove(path)
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    for command in (["mformat", "-i", path, "-C", "-T", "131072", "-h", "64", "-s", "32", "::"],
                    ["mmd", "-i", path, "::/EFI", "::/EFI/BOOT"],
                    ["mcopy", "-i", path, loader, "::/EFI/BOOT/BOOTX64.EFI"]):
        subprocess.run(command, check=True, capture_output=True, text=True, env=env)


def vars_summary(path):
    """Whether a variable store has Secure Boot on, and whose certificates
    are in PK, KEK and db, as virt-fw-vars prints them."""
    if not shutil.which("virt-fw-vars"):
        return "virt-fw-vars not found: the store's keys are not listed"
    result = subprocess.run(["virt-fw-vars", "-i", path, "--print", "-v"], capture_output=True, text=True)
    name, enabled, certs = None, "not set", {}
    for line in (result.stdout + result.stderr).splitlines():
        match = re.match(r"name=(\S+)", line)
        if match:
            name = match.group(1)
        elif name == "SecureBootEnable" and "bool:" in line:
            enabled = line.split("bool:", 1)[1].strip()
        elif name in ("PK", "KEK", "db") and line.strip().startswith("subject "):
            certs.setdefault(name, []).append(line.strip()[len("subject "):])
    return f"SecureBootEnable {enabled}; " + "; ".join(
        f"{key}: {' | '.join(certs.get(key, ['nothing']))}" for key in ("PK", "KEK", "db"))


def signature_evidence():
    if not shutil.which("sbverify"):
        return ["sbverify not found: the loaders' signatures are not shown"]

    def sbverify(*arguments):
        result = subprocess.run(["sbverify", *arguments], capture_output=True, text=True)
        # Its warning about gaps between PE sections says nothing here.
        said = "\n".join(line for line in (result.stdout + result.stderr).splitlines()
                         if not line.startswith("warning:"))
        return f"sbverify {' '.join(rel(a) for a in arguments)}: exit {result.returncode}, {last_line(said)}"

    lines = []
    cert = os.path.join(TEST_KEYS, "db.crt")
    if os.path.isfile(cert):
        lines.append(sbverify("--cert", cert, LOADER_SIGNED))
    lines.append(sbverify("--list", LOADER_UNSIGNED))
    return lines


def try_loader(run, label, loader, variables_source, want_refusal):
    """Boot a disk that holds nothing but `loader`, with Secure Boot on and
    a fresh copy of the variables. With want_refusal, watch for 120 s for
    the firmware's refusal and for any sign of the loader; else wait for the
    loader's prompt. Returns (as wanted, what was seen). Raises GuestEnded
    if QEMU itself died before the end."""
    disk = os.path.join(run.work, label + ".img")
    loader_disk(disk, loader)
    variables = os.path.join(run.work, label + "-vars.fd")
    shutil.copyfile(variables_source, variables)
    os.chmod(variables, 0o600)
    vm = run.guest(label, [(disk, "raw", True)], memory="1G", smp=2,
                   uefi_vars=variables, secure_boot=True)
    started = time.time()
    vm.start()
    try:
        if want_refusal:
            window = run.t(120)
            verdict, other = None, []
            watched = f"in {window:.0f} s"
            while since(started) < window:
                try:
                    index = vm.expect([REFUSED, LOADER], timeout=max(1, window - since(started)))
                except GuestEnded as error:
                    if error.reason:
                        raise
                    # The firmware powered off or reset: nothing more can come.
                    watched = f"before QEMU ended by itself after {since(started)} s"
                    break
                except GuestError:
                    break  # the window is over
                if index == 1:
                    return False, f"the loader ran: {clean(vm.child.after)!r} after {since(started)} s"
                line = clean(vm.child.match.group(1)).strip()
                if is_verdict(line) and verdict is None:
                    verdict = f"{line!r} after {since(started)} s"
                elif not is_verdict(line):
                    other.append(line)
            also = f" (also: {'; '.join(other)})" if other else ""
            if verdict is None:
                return False, f"no Secure Boot refusal and no loader {watched}{also}"
            return True, f"{verdict}; no boot> {watched}{also}"
        seen = []
        while True:
            try:
                index = vm.expect([rb"boot> ", REFUSED], timeout=max(1, run.t(300) - since(started)))
            except GuestEnded as error:
                if error.reason:
                    raise
                return False, str(error)
            except GuestError as error:
                return False, str(error)
            if index == 0:
                banner = re.search(r">> OpenBSD[^\n]*", clean(vm.child.before))
                return True, (f"boot> after {since(started)} s"
                              + (f" ({banner.group(0).strip()})" if banner else "")
                              + (f" (before it: {'; '.join(seen)})" if seen else ""))
            line = clean(vm.child.match.group(1)).strip()
            if is_verdict(line):
                return False, f"refused: {line!r}"
            seen.append(line)  # another boot entry that failed; ours may follow
    finally:
        vm.stop()


def secure_boot(run):
    step = "secure-boot-refuses-unsigned"
    run.report.begin(step)
    if not run.selected(step):
        return run.report.add(step, SKIP, NOT_SELECTED)
    if not run.tools_ok:
        return run.report.add(step, SKIP, "host tools are missing (see preflight)")
    for path in (LOADER_UNSIGNED, LOADER_SIGNED):
        if not os.path.isfile(path):
            return run.report.add(step, SKIP, f"no {rel(path)}: run scripts/alpha/make-release.py")
    # The image's own variables when they exist, so that this proves what
    # the image boots with; before that, the store they are made from.
    source = IMAGE_VARS if os.path.isfile(IMAGE_VARS) else TEST_VARS
    if not os.path.isfile(source):
        return run.report.add(step, SKIP, f"no {rel(TEST_VARS)}: run scripts/alpha/make-test-keys.sh")
    detail = [f"firmware: {guest.OVMF_CODE_SECBOOT}",
              f"variables: a fresh copy of {rel(source)} for each boot",
              f"variables hold: {vars_summary(source)}"] + signature_evidence()
    os.makedirs(run.work, exist_ok=True)
    try:
        say(f"{step}: OpenBSD's unsigned loader, watched for {run.t(120):.0f} s")
        (refused, refusal), first = twice("unsigned loader", lambda suffix: try_loader(
            run, "sb-unsigned" + suffix, LOADER_UNSIGNED, source, True))
        say(f"{step}: the signed loader, the control")
        (reached, control), second = twice("signed loader", lambda suffix: try_loader(
            run, "sb-signed" + suffix, LOADER_SIGNED, source, False))
    except subprocess.CalledProcessError as error:
        # The tools were there (preflight), so this is a failure of the test
        # itself, not a missing input: the step did not test anything.
        return run.report.add(step, FAIL, f"could not make the test disk: {' '.join(error.cmd)}: "
                              f"{last_line(error.stderr or '')}", "\n".join(detail))
    except GuestError as error:
        return run.report.add(step, FAIL, str(error), "\n".join(detail))
    retries = "; ".join(note for note in (first and f"unsigned: {first}", second and f"signed: {second}") if note)
    note = (f"unsigned {'refused' if refused else 'NOT refused'}: {refusal}; "
            f"signed control {'reached' if reached else 'did NOT reach'} the loader: {control}"
            + (f"; {retries}" if retries else ""))
    if refused and not reached:
        note += " (without the control the refusal proves nothing)"
    run.report.add(step, PASS if refused and reached else FAIL, note, "\n".join(detail + [note]))


# ---- 3 to 11: one boot of the image -------------------------------------------

def login(run, vm):
    """At the login: prompt just seen: log in as root, then plain line input
    (no line editor redrawing long lines) and a prompt nothing else prints."""
    vm.sendline("root")
    vm.expect(rb"Password:", timeout=run.t(300))
    vm.send_secret(run.password + "\r")
    if vm.expect([rb"Login incorrect", LOGIN, rb"# "], timeout=run.t(300)) != 2:
        raise GuestError(f"{vm.name}: root could not log in; see {rel(vm.log_path)}")
    vm.sendline("set +o emacs +o vi; PS1='PKR''> '")
    vm.shell_prompt(run.t(120))


def type_at_loader(run, vm, command, seen):
    """Type `command` at the boot loader's prompt and see the loader echo it
    before the line is ended. Any key stops the loader's countdown (five
    seconds), after which it would boot /bsd; once, on a busy host, the
    whole line never reached the loader (run gate-b3: no echo, and /bsd
    booted), so the line is typed again until the loader shows it. Control-U
    first: the loader's own "erase the line", for what an earlier try left.
    The key that ends the line is sent until the loader starts a new line
    (Guest.end_loader_line())."""
    wanted = re.compile(re.escape(command.encode()))
    for attempt in range(1, 11):
        vm.send("\x15" + command)
        try:
            # Not scaled: the echo is there at once or the keys were lost,
            # and the countdown runs on the host's clock.
            index = vm.expect([wanted, BOOTING], timeout=0.7)
        except GuestEnded:
            raise
        except GuestError:
            continue
        if index == 0:
            if attempt > 1:
                seen.append(f"the boot loader showed the typed line at try {attempt}")
            sent = vm.end_loader_line()
            if sent > 1:
                seen.append(f"the boot loader took the end of the typed line at try {sent}")
            return
        if index == 1:
            raise GuestError(f"{vm.name}: the boot loader took no key in its countdown and started "
                             f"{clean(vm.child.match.group(1))} ({attempt} tries to type {command!r}); "
                             f"see {rel(vm.log_path)}")
    raise GuestError(f"{vm.name}: the boot loader never showed the typed line {command!r}; see {rel(vm.log_path)}")


def unlock_and_boot(run, vm, kernel, started, seen):
    """From power-on to the line where the boot loader starts a kernel. The
    loader asks for the passphrase when it first reads the encrypted volume
    (/etc/boot.conf), before its prompt; the other order works too. Returns
    what it boots, such as sr0a:/bsd."""
    asked = prompts = 0
    while True:
        index = vm.expect([PASSPHRASE, rb"boot> ", BOOTING, rb"(?i)incorrect passphrase", REFUSED],
                          timeout=run.t(900))
        if index == 0:
            if asked:
                raise GuestError(f"{vm.name}: the boot loader asked for the passphrase again; see {rel(vm.log_path)}")
            asked = 1
            vm.send_secret(run.passphrase + "\r")
            seen.append(f"passphrase asked after {since(started)} s")
        elif index == 1:
            prompts += 1
            if prompts > 1:
                raise GuestError(f"{vm.name}: the boot loader came back to its prompt: no kernel was loaded; "
                                 f"see {rel(vm.log_path)}")
            if kernel:
                type_at_loader(run, vm, "boot " + kernel, seen)
        elif index == 2:
            booted = clean(vm.child.match.group(1))
            if kernel and not booted.endswith(":" + kernel):
                raise GuestError(f"{vm.name}: the boot loader started {booted}, not {kernel}; see {rel(vm.log_path)}")
            if not asked:
                seen.append("the boot loader asked for no passphrase")
            seen.append(f"{booted} booted after {since(started)} s")
            return booted
        elif index == 3:
            raise GuestError(f"{vm.name}: the boot loader did not take the passphrase; see {rel(vm.log_path)}")
        else:
            line = clean(vm.child.match.group(1)).strip()
            if is_verdict(line):
                raise GuestError(f"{vm.name}: Secure Boot refused the image's loader: {line!r}; see {rel(vm.log_path)}")
            seen.append(f"firmware: {line!r}")


def boot_image(run, label, kernel=None, fresh=False, stop_wanted=False):
    """Power on the image with Secure Boot on, unlock its root volume at the
    boot loader, boot `kernel` (or let the loader's countdown boot /bsd), log
    in as root and set the known prompt. Returns (guest, evidence, details).
    stop_wanted: the boot must instead stop in the single-user shell, as rc
    does when load-time verification cannot be put in force (a kernel without
    it, such as /bsd.base); the shell there is taken, and login: is a failure.
    On an error the guest is stopped and GuestError raised (GuestEnded if
    QEMU ended). fresh: this boot is the retry after QEMU died, so it starts
    from a new layer over the image, not from the disk the dead guest left
    unclean (a failed file system check would stop the boot short of
    login:); the old layer stays beside it until the end."""
    run.boot_log = None
    os.makedirs(run.work, exist_ok=True)
    if fresh and os.path.exists(run.overlay):
        os.replace(run.overlay, os.path.join(run.work, f"before-{label}.qcow2"))
    if not os.path.exists(run.overlay):
        # QEMU writes only to this layer; the image under it is only read.
        made = subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2",
                               "-b", IMAGE, run.overlay], capture_output=True, text=True)
        if made.returncode != 0:
            raise GuestError(f"qemu-img could not make a layer over {rel(IMAGE)}: {last_line(made.stderr)}")
    variables = os.path.join(run.work, label + "-vars.fd")
    shutil.copyfile(IMAGE_VARS, variables)
    os.chmod(variables, 0o600)
    vm = run.guest(label, [(run.overlay, "qcow2", False)], memory=run.memory, smp=run.smp,
                   uefi_vars=variables, secure_boot=True)
    run.boot_log = vm.log_path
    seen = [f"Secure Boot firmware, a copy of {rel(IMAGE_VARS)}"
            + (", a new layer over the image" if fresh else "")]
    started = time.time()
    vm.start()
    try:
        say(f"{label}: firmware, boot loader, passphrase (up to {run.t(900):.0f} s)")
        booted = unlock_and_boot(run, vm, kernel, started, seen)
        say(f"{label}: {booted} booting; waiting up to {run.t(1800):.0f} s for login:")
        index = vm.expect([LOGIN, DDB, SINGLE_USER, NO_ROOT], timeout=run.t(1800))
        if stop_wanted:
            if index != 2:
                why = ("it reached login:, so verification did not fail closed" if index == 0
                       else kernel_stopped(vm.child.before + vm.child.after) if index == 1
                       else "the kernel found no root file system and asks for a root device")
                raise GuestError(f"{vm.name}: the boot did not stop in single-user mode after "
                                 f"{since(started)} s: {why}; see {rel(vm.log_path)}")
            console = clean(vm.child.before)
            seen.append(f"stopped in single-user mode after {since(started)} s")
            vm.sendline("")
            vm.expect(rb"# ", timeout=run.t(120))
            vm.sendline("set +o emacs +o vi; PS1='PKR''> '")
            vm.shell_prompt(run.t(120))
            lines = [line for line in console.splitlines() if re.search(r"(?i)pukara|securelevel", line)]
            return vm, "; ".join(seen), ("console during boot, the lines that name pukara or the "
                                         "securelevel:\n" + "\n".join(lines))
        if index:
            why = (kernel_stopped(vm.child.before + vm.child.after) if index == 1
                   else "rc fell back to the single-user shell" if index == 2
                   else "the kernel found no root file system and asks for a root device")
            raise GuestError(f"{vm.name}: the boot stopped short of login: after {since(started)} s: {why}; "
                             f"see {rel(vm.log_path)}")
        console = clean(vm.child.before)
        seen.append(f"login: after {since(started)} s")
        login(run, vm)
        seen.append("root logged in")
    except GuestError:
        vm.stop()
        raise
    lines = [line for line in console.splitlines()
             if re.search(r"(?i)pukara|securelevel|softraid|vexec|hashes given", line)]
    return vm, "; ".join(seen), ("console during boot, the lines that name pukara, softraid, vexec or the "
                                 "securelevel, or count the hashes given to the kernel:\n" + "\n".join(lines))


def boot_session(run, label, fresh=False):
    """boot_image, then find which gates and smoke tests the image has."""
    vm, evidence, detail = boot_image(run, label, fresh=fresh)
    shell = Shell(run, vm)
    try:
        _, listing = shell.out("ls -1 /usr/pukara/libexec")
        run.found_gates = re.findall(r"^(check-[\w.-]+)\.sh$", listing, re.M)
        _, listing = shell.out(f"ls -1 {TESTS}/*/smoke.sh")
        run.found_crates = re.findall(rf"^{TESTS}/([\w.-]+)/smoke\.sh$", listing, re.M)
    except GuestError:
        vm.stop()
        raise
    return vm, shell, evidence, detail + "\n" + shell.take()


def resync(run, vm):
    """After a command timed out: interrupt it with a Ctrl-C (it reaches the
    guest: see Run.guest) and find the prompt again. False if the shell does
    not answer."""
    try:
        if not vm.child.isalive():
            return False
        vm.send("\x03")
        time.sleep(2)
        vm.sendline("echo PKR''SYNC")
        vm.expect(rb"PKRSYNC\r*\n", timeout=run.t(120))
        vm.shell_prompt(run.t(60))
        return True
    except (GuestError, OSError):
        return False


def step_kernel(run, shell):
    checks = Checks(shell)
    _, version = shell.out("sysctl -n kern.version")
    line = next((line.strip() for line in version.splitlines() if "PukaraBSD" in line), None)
    checks.check(line is not None, f"kern.version says {line!r}" if line
                 else f"kern.version does not say PukaraBSD: {last_line(version)!r}")
    status, output = shell.out("sha256 -q /bsd")
    compare_hash(checks, "/bsd", status, output, run.kernel_sha256,
                 "kernel_sha256 of pukara-image.txt, else 'kernel (bsd.mp)' of report/summary.txt")
    return checks.outcome()


def step_installer(run, shell):
    checks = Checks(shell)
    status, output = shell.out("sha256 -q /var/db/installed.SHA256")
    shell.out("cat /var/db/installed.SHA256")
    compare_hash(checks, "/var/db/installed.SHA256", status, output, run.release_sha256,
                 f"the SHA-256 of {rel(os.path.join(SETS, 'SHA256'))} on this host")
    result, note = checks.outcome()
    if result == FAIL and run.release_changed:
        note += " (build/release/ changed after the image was made: see preflight)"
    return result, note


def step_defaults(run, shell):
    checks = Checks(shell)
    _, flags = shell.out("rcctl get sshd flags")
    checks.check(flags.strip() == "NO", f"rcctl get sshd flags: {flags.strip() or '(nothing)'}")
    # The control: the same listing must show init, or an empty answer
    # (ps failing, say) would read as "no sshd".
    _, processes = shell.out("ps -axo pid,comm")
    sshd = [" ".join(line.split()) for line in processes.splitlines() if re.match(r"\s*\d+\s+sshd", line)]
    if not re.search(r"^\s*1\s+init\s*$", processes, re.M):
        checks.bad(f"ps -axo pid,comm does not list init (the control): {last_line(processes)}")
    else:
        checks.check(not sshd, "no sshd process (ps lists init, the control)" if not sshd
                     else f"sshd runs: {'; '.join(sshd)}")
    _, volumes = shell.out("bioctl softraid0")
    crypto = {disk: state for state, disk in re.findall(
        r"^softraid0\s+\d+\s+(\S+)\s+\d+\s+(sd\d+)\s+CRYPTO\s*$", volumes, re.M)}
    _, mounts = shell.out("mount")
    root = re.search(r"^/dev/(sd\d+)[a-p] on / ", mounts, re.M)
    if not crypto:
        checks.bad(f"bioctl softraid0 shows no CRYPTO volume: {last_line(volumes)}")
    elif not root:
        checks.bad("mount does not show / on an sd disk")
    elif root.group(1) not in crypto:
        checks.bad(f"/ is on {root.group(1)}, not on a CRYPTO volume ({', '.join(sorted(crypto))})")
    else:
        checks.ok(f"/ is on {root.group(1)}, a CRYPTO volume of softraid0 ({crypto[root.group(1)]})")
    # Plans 07 and 26: /tmp, /home and /var do not allow execution.
    for mp in ("/tmp", "/home", "/var"):
        line = re.search(rf"^\S+ on {mp} type \S+ \(([^)]*)\)", mounts, re.M)
        if not line:
            checks.bad(f"mount does not show {mp} as a file system of its own")
            continue
        options = {o.strip() for o in line.group(1).split(",")}
        missing = [o for o in ("noexec", "nosuid", "nodev") if o not in options]
        checks.check(not missing, f"{mp} is mounted {', '.join(sorted(options))}" if not missing else
                     f"{mp} is not {', '.join(missing)} (mount: {line.group(1)})")
    return checks.outcome()


def gate_step(name):
    def step(run, shell):
        path = f"/usr/pukara/libexec/{name}.sh"
        if name not in run.found_gates:
            if name in NEW_GATES:
                return SKIP, "not in this image"
            return FAIL, f"{path} is not in this image"
        control = ""
        if name == "check-listening":
            # The control: with something listening on the loopback address
            # the gate must fail and name it, or "nothing listens" proves
            # nothing. The listener is stopped before the gate runs for real.
            status, output = shell.out(
                f"(nc -l 127.0.0.1 {LISTEN_PORT} >/dev/null 2>&1 & p=$!; sleep 2; "
                f"sh {path} </dev/null 2>&1; s=$?; kill $p; wait $p 2>/dev/null; exit $s)", timeout=600)
            if status != 1 or not re.search(rf"127\.0\.0\.1\.{LISTEN_PORT}\b", output):
                return FAIL, (f"control: with a listener on 127.0.0.1 port {LISTEN_PORT} the gate gave exit "
                              f"{status} and did not name it ({last_line(output)}): its verdict proves nothing")
            control = f"control: a listener on 127.0.0.1 port {LISTEN_PORT} made it fail and was named; "
        status, output = shell.out(f"sh {path} </dev/null 2>&1", timeout=1800)
        result, note = delegated(status, output)
        return result, control + note
    return step


def step_vexec(run, shell):
    # Only what the alpha plan states (A6); the kernel's rules are changing.
    checks = Checks(shell)
    manifest = "/etc/pukara/vexec.manifest"
    status, output = shell.out(f"{KCTL} vexec-status")
    state = re.search(r"mode=(\S+) hashes=(\d+) refused=(\d+)", output)
    _, lines = shell.out(f"wc -l <{manifest}")
    _, distinct = shell.out(f"awk '{{print $NF}}' {manifest} | sort -u | wc -l")
    lines, distinct = number(lines), number(distinct)
    if status != 0 or not state:
        checks.bad(f"{KCTL} vexec-status: {last_line(output)}")
    elif state.group(1) != "enforce":
        checks.bad(f"mode={state.group(1)}, not enforce")
    elif lines is None:
        checks.bad(f"cannot count the lines of {manifest}")
    elif int(state.group(2)) == lines:
        checks.ok(f"mode=enforce with {lines} hashes, one for each line of {manifest}")
    elif int(state.group(2)) == distinct:
        # The kernel keeps a hash that is listed twice (two names for the
        # same content) once, so it counts the different hashes.
        checks.ok(f"mode=enforce with {distinct} hashes: every different hash of the {lines} lines "
                  f"of {manifest}")
    else:
        checks.bad(f"mode=enforce, but {state.group(2)} hashes for {lines} lines ({distinct} different) "
                   f"in {manifest}")

    probe(shell, checks)

    # vexec-cache-test.sh: what the kernel remembers of a file that passed
    # (CJ), and the hash of a file of many pieces (CK).
    for name in ("vexec-test.sh", "vexec-cache-test.sh"):
        test = f"{TESTS}/{name}"
        status, _ = shell.out(f"test -f {test}")
        if status != 0:
            checks.bad(f"{test} is not in this image")
            continue
        status, output = shell.out(f"sh {test} </dev/null 2>&1", timeout=1800)
        result, note = delegated(status, output)
        checks.add(result, f"{name} {note}")
    return checks.outcome()


def probe(shell, checks):
    """A changed copy of /bin/echo must be refused by the kernel. The copies
    are on /usr: /tmp is noexec on the image (plans 07 and 26), and there the
    exec would fail with "Permission denied" (EACCES) before the kernel looks
    at the file. Both are immutable, so that only the hash can refuse the
    changed one: a copy that can change is refused as "not immutable", even an
    exact one, and would show nothing about a changed program. The exact copy
    is the control; it must run, or the refusal of the other proves nothing.
    The refusal must be the kernel's: EPERM, the kernel's count up by exactly
    one, and its log line naming the file, "not listed" and the copy's hash.
    Immutable at securelevel 2, the copies stay in this run's layer."""
    status, output = shell.out(
        "install -d -o root -g wheel -m 755 /usr/pukara/test-work && "
        "d=$(mktemp -d /usr/pukara/test-work/probe.XXXXXXXXXX) && chmod 755 $d && "
        "cp /bin/echo $d/same && cp /bin/echo $d/changed && echo >>$d/changed && "
        "chmod 755 $d/same $d/changed && chflags schg $d/same $d/changed && echo PROBE=$d")
    made = re.search(r"^PROBE=(\S+)$", output, re.M)
    if status != 0 or not made:
        return checks.bad(f"could not make the immutable copies of /bin/echo: {last_line(output)}")
    where = made.group(1)
    status, output = shell.out(f"{where}/same hi")
    if status != 0 or not re.search(r"^hi$", output, re.M):
        return checks.bad(f"control: an immutable exact copy of /bin/echo did not run (exit {status}: "
                          f"{last_line(output)}), so a refusal of the changed copy would prove nothing")
    checks.ok("control: an immutable exact copy of /bin/echo runs")
    _, digest = shell.out(f"sha256 -q {where}/changed")
    _, before = shell.out(f"{KCTL} vexec-status")
    status, output = shell.out(f"{where}/changed hi")
    _, after = shell.out(f"{KCTL} vexec-status")
    _, logged = shell.out(f"dmesg | grep -F 'vexec: refused exec of {where}/changed by ' | tail -n 1")
    if status == 0 or re.search(r"^hi$", output, re.M):
        return checks.bad(f"a changed copy of /bin/echo ran (exit {status})")
    if "Operation not permitted" not in output:
        checks.bad(f"a changed copy of /bin/echo did not run, but not by the kernel's refusal (EPERM): "
                   f"exit {status}: {last_line(output)}")
    else:
        checks.ok(f"a changed copy of /bin/echo is refused with EPERM ({last_line(output)})")
    counts = [number(text.partition("refused=")[2]) for text in (before, after)]
    if None in counts or counts[1] != counts[0] + 1:
        checks.bad(f"the kernel's refusals went from {counts[0]} to {counts[1]}, not up by one")
    else:
        checks.ok(f"the kernel's refusals went from {counts[0]} to {counts[1]}")
    want = hex64(digest)
    if not want or f": not listed, sha256 {want}" not in logged:
        checks.bad(f"the kernel's log has no line 'refused exec of {where}/changed ...: not listed, "
                   f"sha256 {want}' (it has: {logged.strip() or 'nothing'})")
    else:
        checks.ok(f"the kernel logged it: {logged.strip()}")


def step_cells(run, shell):
    test = f"{TESTS}/cells-test.sh"
    status, _ = shell.out(f"test -f {test}")
    if status != 0:
        return FAIL, f"{test} is not in this image"
    status, output = shell.out(f"sh {test} </dev/null 2>&1", timeout=1800)
    return delegated(status, output)


def prototype_step(crate):
    def step(run, shell):
        smoke = f"{TESTS}/{crate}/smoke.sh"
        if crate not in run.found_crates:
            return FAIL, f"{smoke} is not in this image"
        program = f"/usr/pukara/bin/{CRATES.get(crate, 'pukara-' + crate)}"
        status, _ = shell.out(f"test -x {program}")
        if status != 0:
            if crate not in CRATES:
                return SKIP, f"no program known for this crate ({program} is not there): add it to CRATES"
            return FAIL, f"{program} is not in this image"
        # Each smoke test makes its own directory under /tmp, finds its
        # workers beside itself ($0), and is given the program by full path.
        status, output = shell.out(f"(cd /tmp && exec sh {smoke} {program}) </dev/null 2>&1", timeout=1800)
        return delegated(status, output)
    return step


def halt(run, vm):
    """halt -p, and QEMU must end by itself. Returns the seconds it took."""
    started = time.time()
    vm.sendline("halt -p")
    vm.wait_exit(run.t(300))
    reason = vm.abnormal_end()
    if reason:
        raise GuestEnded(f"{vm.name}: QEMU died after halt -p ({reason}); see {rel(vm.log_path)}", reason)
    return since(started)


def step_shutdown(run, shell):
    return PASS, f"QEMU exited {halt(run, shell.vm)} s after halt -p"


def session(run):
    names = session_names(run, "boot")
    if not any(run.selected(name) for name in names):
        for name in names:
            run.report.add(name, SKIP, NOT_SELECTED)
        return
    if run.missing or not run.tools_ok:
        reason = NO_IMAGE if run.missing else "host tools are missing (see preflight)"
        for name in names:
            run.report.add(name, SKIP, reason)
        return

    run.report.begin("boot")
    try:
        (vm, shell, evidence, detail), retried = twice(
            "boot", lambda suffix: boot_session(run, "boot" + suffix, fresh=bool(suffix)))
    except GuestError as error:
        run.report.add("boot", FAIL, str(error), console_tail(run.boot_log) if run.boot_log else "")
        for name in session_names(run, "kernel-identity"):
            run.report.add(name, SKIP, "no shell: the boot step failed")
        return
    run.report.add("boot", PASS, evidence + (f"; {retried}" if retried else ""), detail)
    spare = 0 if retried else 1     # QEMU may die once in all

    plan = ([("kernel-identity", step_kernel), ("installer-verified", step_installer),
             ("defaults", step_defaults)]
            + [(f"gate:{name}", gate_step(name)) for name in run.gates()]
            + [("vexec", step_vexec), ("cells", step_cells)]
            + [(f"prototype:{crate}", prototype_step(crate)) for crate in run.crates()]
            + [("shutdown", step_shutdown)])
    dead, again, index = None, {}, 0
    while index < len(plan):
        name, function = plan[index]
        run.report.begin(name)
        # shutdown always runs: it ends the session.
        if not run.selected(name) and name != "shutdown":
            run.report.add(name, SKIP, NOT_SELECTED)
            index += 1
            continue
        if dead:
            run.report.add(name, SKIP, dead)
            index += 1
            continue
        try:
            result, note = function(run, shell)
        except GuestEnded as error:
            if error.reason and spare:
                spare = 0
                shell.note(f"QEMU died during this step ({error.reason}); booting again to run it once more")
                vm.stop()
                try:
                    vm, new_shell, evidence, detail = boot_session(run, "boot-again", fresh=True)
                except GuestError as failure:
                    result, note = FAIL, f"QEMU died ({error.reason}), and booting again failed: {failure}"
                    dead = f"no guest: QEMU died during {name}"
                else:
                    new_shell.lines = shell.lines + [f"booted again: {evidence}", detail]
                    shell, again[name] = new_shell, error.reason
                    continue
            elif error.reason:
                result, note = FAIL, f"QEMU died a second time: {error.reason}"
                dead = f"no guest: QEMU died during {name}"
            else:
                result, note = FAIL, str(error)
                dead = f"no guest: QEMU ended during {name}"
        except GuestError as error:
            result, note = FAIL, str(error)
            stopped = kernel_stopped(vm.child.before or b"")
            if stopped:
                note += f"; the kernel stopped: {stopped}"
                dead = f"no shell: the kernel stopped during {name}"
            elif not resync(run, vm):
                dead = f"no shell: it stopped answering during {name}"
        if name in again:
            note += f" (run twice: QEMU died during the first run, {again[name]})"
        run.report.add(name, result, note, shell.take())
        index += 1
    vm.stop()


# ---- 12. base-kernel-fallback -------------------------------------------------

def base_attempt(run, label, fresh=False):
    # /bsd.base has no load-time verification, so rc stops the boot in
    # single-user mode (fail closed): it is the kernel to repair from, never
    # a way to run the system unverified.
    vm, evidence, detail = boot_image(run, label, kernel="/bsd.base", fresh=fresh, stop_wanted=True)
    shell = Shell(run, vm)
    shell.note(detail)
    checks = Checks(shell)
    try:
        said = ("no load-time verification" in detail and "LOAD-TIME VERIFICATION IS NOT IN FORCE" in detail)
        checks.check(said, "rc said why it stopped (no load-time verification in this kernel)" if said
                     else "the console does not show rc's reason for the stop")
        _, level = shell.out("sysctl -n kern.securelevel")
        checks.check(level.strip() == "0", f"securelevel {level.strip()} in the single-user shell")
        status, _ = shell.out(f"test -x {KCTL}")
        if status != 0:
            checks.bad(f"{KCTL} is not in the image: the kernel cannot be asked")
        else:
            status, output = shell.out(f"{KCTL} vexec-status 2>&1")
            # It must run and be told no by the kernel; 126 and up mean the
            # shell could not run it or it was killed, which shows nothing.
            if status == 0:
                checks.bad(f"pukara-kctl vexec-status works on /bsd.base: {last_line(output)}")
            elif status < 126 and "this kernel has no load-time verification" in output:
                # The control is the vexec step: the same command works on /bsd.
                checks.ok(f"pukara-kctl vexec-status fails, as it must here (exit {status}: {last_line(output)})")
            else:
                checks.bad(f"pukara-kctl vexec-status on /bsd.base did not fail for want of the kernel's "
                           f"interface (exit {status}: {last_line(output)})")
        status, output = shell.out("sha256 -q /bsd.base")
        compare_hash(checks, "/bsd.base", status, output, run.base_kernel_sha256,
                     "base_kernel_sha256 of pukara-image.txt, else 'base kernel (bsd)' of report/summary.txt")
        shell.out("sysctl -n kern.version")
        checks.ok(f"halt -p ended QEMU after {halt(run, vm)} s")
    except GuestEnded as error:
        if error.reason:
            raise
        checks.bad(str(error))
    except GuestError as error:
        checks.bad(str(error))
    finally:
        vm.stop()
    result, note = checks.outcome()
    return result, f"{evidence}; {note}", shell.take()


def base_kernel(run):
    step = "base-kernel-fallback"
    run.report.begin(step)
    if not run.selected(step):
        return run.report.add(step, SKIP, NOT_SELECTED)
    if run.missing:
        return run.report.add(step, SKIP, NO_IMAGE)
    if not run.tools_ok:
        return run.report.add(step, SKIP, "host tools are missing (see preflight)")
    try:
        (result, note, detail), retried = twice(
            step, lambda suffix: base_attempt(run, "base" + suffix, fresh=bool(suffix)))
    except GuestError as error:
        return run.report.add(step, FAIL, str(error), console_tail(run.boot_log) if run.boot_log else "")
    if run.one_kernel:
        # Not a failure of this step, but its PASS must not read as proof
        # that the image has a prototype kernel and a different fallback.
        note += "; but /bsd.base is the same file as /bsd (kernel_sha256 = base_kernel_sha256)"
    run.report.add(step, result, note + (f"; {retried}" if retried else ""), detail)


# ---- 13. etc-fail-closed -------------------------------------------------------

# The file the trial changes, and what the boot must say about it.
ETC_VICTIM = "/etc/pf.conf"
ETC_SAID = (ETC_VICTIM + " is not the file of the release",
            "/etc IS NOT AS THE RELEASE AND THIS MACHINE'S SETUP LEFT IT")


def etc_attempt(run, label, fresh=False):
    # Somebody with the console and the passphrase boots the repair kernel
    # (securelevel 0 in its shell), changes a file of /etc and leaves it
    # immutable as it was. The next boot of /bsd must stop and name the file.
    vm, evidence, detail = boot_image(run, label + "-change", kernel="/bsd.base", fresh=fresh, stop_wanted=True)
    shell = Shell(run, vm)
    shell.note(detail)
    checks = Checks(shell)
    changed = False
    try:
        status, before = shell.out(f"sha256 -q {ETC_VICTIM}")
        status, output = shell.out(
            f"chflags noschg {ETC_VICTIM} && echo '# boot-test: one line more' >>{ETC_VICTIM} && "
            f"chflags schg {ETC_VICTIM} && sync && sha256 -q {ETC_VICTIM}")
        changed = status == 0 and last_line(output) != last_line(before)
        checks.check(changed, f"{ETC_VICTIM} changed from the shell of /bsd.base and made immutable again"
                     if changed else f"{ETC_VICTIM} could not be changed (exit {status}: {last_line(output)})")
        checks.ok(f"halt -p ended QEMU after {halt(run, vm)} s")
    except GuestEnded as error:
        if error.reason:
            raise
        checks.bad(str(error))
    except GuestError as error:
        checks.bad(str(error))
    finally:
        vm.stop()
    if not changed:
        result, note = checks.outcome()
        return result, f"{evidence}; {note}", shell.take()
    first = shell.take()
    vm, evidence2, detail = boot_image(run, label + "-boot", stop_wanted=True)
    shell = Shell(run, vm)
    shell.note(detail)
    checks2 = Checks(shell)
    try:
        for text in ETC_SAID:
            checks2.check(text in detail, f"the boot said: {text}" if text in detail
                          else f"the console does not show: {text}")
        in_force = "load-time verification: mode=enforce" in detail
        checks2.check(in_force, "load-time verification was in force before /etc was checked" if in_force
                      else "the console does not show load-time verification in force before the check")
        _, level = shell.out("sysctl -n kern.securelevel")
        checks2.check(level.strip() == "0", f"securelevel {level.strip()} in the single-user shell")
        checks2.ok(f"halt -p ended QEMU after {halt(run, vm)} s")
    except GuestEnded as error:
        if error.reason:
            raise
        checks2.bad(str(error))
    except GuestError as error:
        checks2.bad(str(error))
    finally:
        vm.stop()
    result1, note1 = checks.outcome()
    result2, note2 = checks2.outcome()
    result = PASS if result1 == PASS and result2 == PASS else FAIL
    return result, f"{evidence}; {note1}; then /bsd: {evidence2}; {note2}", first + shell.take()


def etc_fail_closed(run):
    step = "etc-fail-closed"
    run.report.begin(step)
    if not run.selected(step):
        return run.report.add(step, SKIP, NOT_SELECTED)
    if run.missing:
        return run.report.add(step, SKIP, NO_IMAGE)
    if not run.tools_ok:
        return run.report.add(step, SKIP, "host tools are missing (see preflight)")
    if run.one_kernel:
        return run.report.add(step, FAIL, "/bsd.base is the same file as /bsd: there is no shell to change /etc from")
    try:
        (result, note, detail), retried = twice(
            step, lambda suffix: etc_attempt(run, "etc" + suffix, fresh=bool(suffix)))
    except GuestError as error:
        return run.report.add(step, FAIL, str(error), console_tail(run.boot_log) if run.boot_log else "")
    run.report.add(step, result, note + (f"; {retried}" if retried else ""), detail)


# ---- 14. vexec-fail-closed -----------------------------------------------------

# Decision CM: every failure of /etc/pukara/rc.vexec stops the boot of /bsd in
# single-user mode, before any daemon or login. base-kernel-fallback tries a
# kernel without verification; this step tries the others, one at a time:
# each is made from the shell of /bsd.base (securelevel 0), /bsd is booted
# and must stop with rc.vexec's own message for it, and the next shell of
# /bsd.base undoes it. Files are changed in place (their inodes, owners and
# modes stay) and their immutable flag is put back; the saved copies are in
# VEXEC_SAVE, on /usr, outside every table of the check of /etc.
VEXEC_SAVE = "/usr/pukara/test-work/vfc"
VEXEC_LIST = "/etc/pukara/vexec.manifest"
VEXEC_MODE = "/etc/pukara/vexec.mode"
VEXEC_KCTL_AWAY = KCTL + ".boot-test"
NOT_IN_FORCE = "pukara: LOAD-TIME VERIFICATION IS NOT IN FORCE"
# What /etc/rc prints once it is past the point where rc.vexec stops it.
DAEMONS = re.compile(r"starting (?:early|RPC|network|local) daemons")
# The line etc-fail-closed adds to its file, taken off again here.
ETC_MARK = "# boot-test: one line more"


def edit_in_place(name, path, new):
    """Shell commands (each short: the terminal's line buffer takes 255
    characters): save `path`, write what the command `new` prints into it
    ($s is the saved copy), put back its immutable flag if it had one, and
    print the hash before and after."""
    return [f"f={path}; s={VEXEC_SAVE}/{name}; mkdir -p {VEXEC_SAVE} && cat $f >$s",
            "find $f -flags -schg >$s.flag && chflags noschg $f",
            f"{{ {new}; }} >$f",
            "[ ! -s $s.flag ] || chflags schg $f",
            "sync; ls -lo $f; echo BEFORE=$(sha256 -q $s) AFTER=$(sha256 -q $f)"]


def undo_in_place(name, path):
    return [f"f={path}; s={VEXEC_SAVE}/{name}; chflags noschg $f && cat $s >$f",
            "[ ! -s $s.flag ] || chflags schg $f",
            "cmp $s $f && rm -f $s $s.flag && sync",
            "ls -lo $f; echo RESTORED=$(sha256 -q $f)"]


# The loading tool goes away by a rename in its own directory, and comes back.
KCTL_AWAY = [f"k={KCTL}; d=${{k%/*}}; v={VEXEC_SAVE}; mkdir -p $v",
             "find $d -prune -flags -schg >$v/dir.flag && find $k -flags -schg >$v/kctl.flag",
             "[ ! -s $v/dir.flag ] || chflags noschg $d",
             f"chflags noschg $k && mv $k {VEXEC_KCTL_AWAY}",
             "[ ! -s $v/dir.flag ] || chflags schg $d",
             f"sync; ls -lo {VEXEC_KCTL_AWAY}; test ! -e $k && echo AWAY"]
KCTL_BACK = [f"k={KCTL}; d=${{k%/*}}; v={VEXEC_SAVE}; [ ! -s $v/dir.flag ] || chflags noschg $d",
             f"mv {VEXEC_KCTL_AWAY} $k && {{ [ ! -s $v/kctl.flag ] || chflags schg $k; }}",
             "[ ! -s $v/dir.flag ] || chflags schg $d",
             "rm -f $v/dir.flag $v/kctl.flag; sync; ls -lo $k; test -x $k && echo BACK"]

# (name, what it is, the change, its undo, what the stopped boot must print).
# The signature: one character of the base64 of the signature bytes (the
# 41st of the second line, past the key number) replaced by another, so that
# the file stays well formed and only the signature is wrong.
VEXEC_CASES = (
    ("signature", "a bad signature on the list",
     edit_in_place("sig", VEXEC_LIST + ".sig",
                   "c=$(sed -n 2p $s | cut -c41); n=A; [ \"$c\" != A ] || n=B; "
                   "sed \"2s/^\\(.\\{40\\}\\)./\\1$n/\" $s"),
     undo_in_place("sig", VEXEC_LIST + ".sig"),
     ("pukara: THE VERIFICATION LIST DOES NOT VERIFY",)),
    ("malformed", "a malformed line in the list",
     edit_in_place("list", VEXEC_LIST, "cat $s; echo 'boot-test: not a manifest line'"),
     undo_in_place("list", VEXEC_LIST),
     (f"pukara-kctl: {VEXEC_LIST}: not a manifest line: boot-test: not a manifest line",
      "pukara: the kernel did not take the whole list")),
    ("no-kctl", "the loading tool missing", KCTL_AWAY, KCTL_BACK,
     (f"pukara: {KCTL} is missing or cannot be run",)),
    ("mode-off", "the mode 'off'",
     edit_in_place("mode", VEXEC_MODE, "echo off"), undo_in_place("mode", VEXEC_MODE),
     (f"pukara: {VEXEC_MODE} says 'off', not enforce or report",)),
    # rc.vexec takes "report" (it loads the list and starts reporting); what
    # stops the boot then is the check of /etc (CV), which follows it.
    ("mode-report", "the mode 'report' (rc.vexec accepts it; the check of /etc stops it)",
     edit_in_place("mode", VEXEC_MODE, "echo report"), undo_in_place("mode", VEXEC_MODE),
     ("pukara: load-time verification: mode=report",
      f"{VEXEC_MODE} is not the file of the release")),
)


def boot_console(vm):
    """The console of the latest kernel's boot, from the loader's "booting"
    line to now, as plain text."""
    vm.log.flush()
    with open(vm.log_path, "rb") as handle:
        text = clean(handle.read())
    at = text.rfind("booting ")
    return text[at:] if at >= 0 else text


def stopped_before_daemons(shell, checks, console, what):
    """The boot stopped before any daemon or login: nothing on the console
    says that rc went on, and ps shows no daemon (init is the control)."""
    went_on = [line.strip() for line in console.splitlines() if DAEMONS.search(line) or LOGIN.search(line.encode())]
    checks.check(not went_on, f"{what}: no daemon started and no login: on the console" if not went_on
                 else f"{what}: rc went on: {'; '.join(went_on)}")
    _, processes = shell.out("ps -axo comm")
    names = set(processes.split())
    daemons = sorted(names & {"syslogd", "cron", "sshd", "ntpd", "getty", "smtpd", "pflogd", "slaacd", "dhcpleased"})
    if "init" not in names:
        checks.bad(f"{what}: ps -axo comm does not list init (the control): {last_line(processes)}")
    else:
        checks.check(not daemons, f"{what}: ps shows no daemon (init listed)" if not daemons
                     else f"{what}: daemons run: {', '.join(daemons)}")
    _, level = shell.out("sysctl -n kern.securelevel")
    checks.check(level.strip() == "0", f"{what}: securelevel {level.strip()} in the single-user shell")


def vexec_base_shell(run, label, fresh, commands, checks, extra=None):
    """Boot /bsd.base to its single-user shell, run each (command, what,
    wanted) in it, power off. A command must exit 0 and print `wanted`.
    Returns (all ran and printed what they must, the shell's log)."""
    vm, evidence, detail = boot_image(run, label, kernel="/bsd.base", fresh=fresh, stop_wanted=True)
    shell = Shell(run, vm)
    shell.note(f"{label}: {evidence}")
    good = True
    try:
        for lines, what, wanted in commands:
            for command in lines:
                status, output = shell.out(command)
                if status != 0:
                    break
            done = status == 0 and wanted in output
            hashes = re.search(r"BEFORE=(\S*) AFTER=(\S*)", output)
            if done and hashes and (hashes.group(1) == hashes.group(2) or not hex64(hashes.group(1))):
                done, output = False, f"the file did not change: {hashes.group(0)}"
            good = good and done
            if not done:
                checks.bad(f"{what}: `{command}` exit {status}: {last_line(output)}")
        if extra and good:
            good = extra(shell, checks)
        halt(run, vm)
    except GuestEnded as error:
        if error.reason:
            raise
        checks.bad(f"{label}: {error}")
        good = False
    except GuestError as error:
        checks.bad(f"{label}: {error}")
        good = False
    finally:
        vm.stop()
    return good, shell.take()


def vexec_case_boot(run, label, case, checks):
    """Boot /bsd with the failure made: it must stop in single-user mode with
    the case's messages on the console. Returns the log."""
    name, what, _, _, said = case
    try:
        vm, evidence, _ = boot_image(run, label, stop_wanted=True)
    except GuestEnded as error:
        if error.reason:
            raise
        checks.bad(f"{what}: {error}")
        return ""
    except GuestError as error:
        checks.bad(f"{what}: {error}")
        return ""
    shell = Shell(run, vm)
    try:
        console = boot_console(vm)
        shell.note(f"{label}: {evidence}\nconsole, the lines of rc.vexec and rc:\n" + "\n".join(
            line for line in console.splitlines() if re.search(r"pukara|daemons|signify|single-user", line)))
        missing = [text for text in (NOT_IN_FORCE,) + said if text not in console]
        checks.check(not missing, f"{what}: stopped in single-user mode; the console says: "
                     + " / ".join(repr(text) for text in said) if not missing
                     else f"{what}: stopped, but the console does not show: "
                     + " / ".join(repr(text) for text in missing))
        stopped_before_daemons(shell, checks, console, name)
        halt(run, vm)
    except GuestEnded as error:
        if error.reason:
            raise
        checks.bad(f"{what}: {error}")
    except GuestError as error:
        checks.bad(f"{what}: {error}")
    finally:
        vm.stop()
    return shell.take()


def vexec_control(run, label, checks, extra=None):
    """The control: with every change undone, /bsd boots to login: with the
    list in force (and the check of /etc passing, or rc would have stopped).
    extra(shell, checks) runs in the logged-in shell."""
    try:
        vm, evidence, _ = boot_image(run, label)
    except GuestEnded as error:
        if error.reason:
            raise
        checks.bad(f"control: {error}")
        return ""
    except GuestError as error:
        checks.bad(f"control: {error}")
        return ""
    shell = Shell(run, vm)
    try:
        console = boot_console(vm)
        shell.note(f"{label}: {evidence}")
        etc = re.search(r"pukara: /etc: [^\n]*", console)
        _, status = shell.out(f"{KCTL} vexec-status")
        good = bool(re.search(r"mode=enforce hashes=[1-9]", status)) and etc is not None
        checks.check(good, f"control: with every change undone /bsd reached login: ({evidence.split('; ')[-2]}); "
                     f"{last_line(status)}; {etc.group(0) if etc else 'no line of the check of /etc'}" if good
                     else f"control: /bsd reached login:, but vexec-status says {last_line(status)!r} and the "
                     f"check of /etc said {etc.group(0) if etc else 'nothing'}")
        if extra:
            extra(shell, checks)
        halt(run, vm)
    except GuestEnded as error:
        if error.reason:
            raise
        checks.bad(f"control: {error}")
    except GuestError as error:
        checks.bad(f"control: {error}")
    finally:
        vm.stop()
    return shell.take()


# Decision GM: the root directory is immutable, and an upgrade must clear the
# flag from a kernel that runs at securelevel 0. The last shell of /bsd.base
# above shows that route: the flag refuses a new name in / even there (the
# control), it can be cleared, and then a file can be made and removed in /.
# The flag is left cleared; the control boot of /bsd that follows must find
# it set again (rc.securelevel). Every earlier step ran with / immutable.
UPGRADE_PROBE = "/boot-test-upgrade"
SCHG = re.compile(r"\bschg\b")


def upgrade_route(shell, checks):
    _, before = shell.out("ls -ldo /")
    if not SCHG.search(before):
        checks.bad(f"GM: / is not immutable at the start: {last_line(before)}")
        return False
    status, output = shell.out(f"touch {UPGRADE_PROBE} 2>&1; test ! -e {UPGRADE_PROBE}")
    if status != 0 or "Operation not permitted" not in output:
        checks.bad(f"GM: with the flag on / a new file in / was not refused (exit {status}: {last_line(output)})")
        return False
    status, output = shell.out(f"chflags noschg / && touch {UPGRADE_PROBE} && test -f {UPGRADE_PROBE} && "
                               f"rm {UPGRADE_PROBE} && test ! -e {UPGRADE_PROBE} && sync && ls -ldo /")
    if status != 0 or SCHG.search(last_line(output)):
        checks.bad(f"GM: the upgrade's route failed (exit {status}: {last_line(output)})")
        return False
    checks.ok(f"GM: at securelevel 0 a new file in / is refused while / is immutable, and after "
              f"chflags noschg / one was made and removed; / left without the flag ({last_line(output)})")
    return True


def root_flag_back(shell, checks):
    """GM: after the boot of /bsd, rc.securelevel has set the flag on / again."""
    _, after = shell.out("ls -ldo /")
    _, flagged = shell.out("find / -prune -flags -schg")
    back = bool(SCHG.search(last_line(after))) and flagged.strip() == "/"
    checks.check(back, f"GM: / has its flag again after the boot to login: ({last_line(after)})" if back
                 else f"GM: / is still not immutable after a boot to login: ({last_line(after)})")


def vexec_attempt(run, label, fresh=False):
    checks, logs = Checks(), []
    # etc-fail-closed leaves its changed file on this run's layer: undo it
    # first (only if its line is there), so that the control can pass.
    undo = [([f"f=/etc/pf.conf; v={VEXEC_SAVE}; mkdir -p $v; tail -n 1 $f >$v/last; rm -f $v/pf",
              f"echo '{ETC_MARK}' | cmp -s - $v/last && sed '$d' $f >$v/pf; rm $v/last",
              "if [ -f $v/pf ]; then chflags noschg $f && cat $v/pf >$f && chflags schg $f && echo PF=undone; "
              "else echo PF=untouched; fi",
              "rm -f $v/pf; sync; ls -lo $f; echo PF=done"],
             "etc-fail-closed's line in /etc/pf.conf taken off", "PF=done")]
    for number, case in enumerate(VEXEC_CASES):
        name, what, make, back, _ = case
        wanted = "AWAY" if make == KCTL_AWAY else "AFTER="
        good, log = vexec_base_shell(run, f"{label}-{name}-make", fresh and number == 0,
                                     undo + [(make, f"{what}: the change from /bsd.base", wanted)], checks)
        logs.append(log)
        if not good:
            break
        logs.append(vexec_case_boot(run, f"{label}-{name}", case, checks))
        undo = [(back, f"{what}: the undo from /bsd.base", "BACK" if back == KCTL_BACK else "RESTORED=")]
    else:
        good, log = vexec_base_shell(run, f"{label}-undo", False, undo + [
            ([f"rm -rf {VEXEC_SAVE} && echo CLEAN"], "removing the saved copies", "CLEAN")], checks,
            upgrade_route)
        logs.append(log)
        if good:
            logs.append(vexec_control(run, f"{label}-control", checks, root_flag_back))
    result, note = checks.outcome()
    return result, note, "\n".join(log for log in logs if log)


def vexec_fail_closed(run):
    step = "vexec-fail-closed"
    run.report.begin(step)
    if not run.selected(step):
        return run.report.add(step, SKIP, NOT_SELECTED)
    if run.missing:
        return run.report.add(step, SKIP, NO_IMAGE)
    if not run.tools_ok:
        return run.report.add(step, SKIP, "host tools are missing (see preflight)")
    if run.one_kernel:
        return run.report.add(step, FAIL, "/bsd.base is the same file as /bsd: there is no shell to make the "
                              "failures from")
    try:
        (result, note, detail), retried = twice(
            step, lambda suffix: vexec_attempt(run, "vexec-fc" + suffix, fresh=bool(suffix)))
    except GuestError as error:
        return run.report.add(step, FAIL, str(error), console_tail(run.boot_log) if run.boot_log else "")
    run.report.add(step, result, note + (f"; {retried}" if retried else ""), detail)


# ---- kernel-log-rotation (decision GP) -----------------------------------------

def kernel_log_rotation(run):
    """Decision GP across a real reboot, on a new layer over the image (the
    layer of the steps before holds a changed /etc). The first boot of /bsd
    finds /var/log/kernel under 1 MiB and moves nothing (the control); there
    it is made larger than 1 MiB by appending. The next boot must have moved
    it to /var/log/kernel.1, with the same content and immutable, and put a
    new small append-only file in its place, which still takes refusals."""
    step, log = "kernel-log-rotation", "/var/log/kernel"
    run.report.begin(step)
    if not run.selected(step):
        return run.report.add(step, SKIP, NOT_SELECTED)
    if run.missing or not run.tools_ok:
        return run.report.add(step, SKIP, NO_IMAGE if run.missing else "host tools are missing (see preflight)")

    def attempt(suffix):
        vm, evidence, detail = boot_image(run, "kernlog-small" + suffix, fresh=True)
        shell = Shell(run, vm)
        shell.note(detail)
        checks, want = Checks(shell), None
        try:
            checks.check("moved to" not in detail, "control: the first boot moved nothing" if "moved to" not in detail
                         else "the first boot of a new layer moved the record")
            status, _ = shell.out(f"test -e {log}.1")
            checks.check(status != 0, f"control: no {log}.1 after a boot with the file under 1 MiB"
                         if status != 0 else f"{log}.1 exists after the first boot")
            # syslogd stops, so that nothing appends after the hash is taken.
            shell.out("rcctl stop syslogd")
            status, output = shell.out(
                f"jot -b 'boot-test: decision GP, a line to make the record of refusals large' 20000 >>{log} && "
                f"sync && stat -f %z {log} && sha256 -q {log}")
            lines = output.split()
            if status == 0 and len(lines) >= 2 and lines[-2].isdigit() and int(lines[-2]) > 1048576 \
                    and hex64(lines[-1]):
                want = lines[-1]
                checks.ok(f"{log} appended to, {lines[-2]} bytes, SHA-256 {short(want)}")
            else:
                checks.bad(f"could not make {log} larger than 1 MiB (exit {status}: {last_line(output)})")
            checks.ok(f"halt -p ended QEMU after {halt(run, vm)} s")
        except GuestEnded as error:
            if error.reason:
                raise
            checks.bad(str(error))
        except GuestError as error:
            checks.bad(str(error))
        finally:
            vm.stop()
        first = shell.take()
        if want is None:
            result, note = checks.outcome()
            return result, f"{evidence}; {note}", first
        vm, evidence2, detail = boot_image(run, "kernlog-large" + suffix)
        shell = Shell(run, vm)
        shell.note(detail)
        checks2 = Checks(shell)
        try:
            said = f"pukara: {log} moved to {log}.1, immutable; a new {log}"
            checks2.check(said in detail, f"the boot said: {said}" if said in detail
                          else f"the console does not show: {said}")
            status, output = shell.out(f"sha256 -q {log}.1; ls -lo {log}.1 {log}; stat -f %z {log}")
            lines = output.splitlines()
            checks2.check(status == 0 and lines[:1] == [want], f"{log}.1 has the content of the first boot"
                          if lines[:1] == [want] else f"{log}.1 is not the file of the first boot: {last_line(output)}")
            flags = {line.split()[-1]: line.split()[4] for line in lines[1:3] if len(line.split()) >= 6}
            checks2.check("schg" in flags.get(f"{log}.1", "").split(","), f"{log}.1 is immutable "
                          f"(flags {flags.get(f'{log}.1')})")
            checks2.check("sappnd" in flags.get(log, "").split(","), f"the new {log} is append-only "
                          f"(flags {flags.get(log)})")
            size = lines[-1].strip() if lines else ""
            checks2.check(size.isdigit() and int(size) < 65536, f"the new {log} is small ({size} bytes)")
            # A refusal of this boot must arrive in the new file.
            line = "vexec: refused exec of $d/copy by "
            status, output = shell.out(
                "(install -d -o root -g wheel -m 755 /usr/pukara/test-work && "
                "d=$(mktemp -d /usr/pukara/test-work/gp.XXXXXXXXXX) && chmod 755 $d && "
                "cp /bin/echo $d/copy && chmod 755 $d/copy && sleep 1; $d/copy hi; i=0; "
                f"while ! grep -qF \"{line}\" {log} && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done; "
                f"grep -F \"{line}\" {log}; s=$?; rm -rf $d; exit $s)", timeout=300)
            checks2.check(status == 0, f"a refusal arrived in the new {log}: {last_line(output)}" if status == 0
                          else f"no refusal arrived in the new {log}: {last_line(output)}")
            checks2.ok(f"halt -p ended QEMU after {halt(run, vm)} s")
        except GuestEnded as error:
            if error.reason:
                raise
            checks2.bad(str(error))
        except GuestError as error:
            checks2.bad(str(error))
        finally:
            vm.stop()
        result1, note1 = checks.outcome()
        result2, note2 = checks2.outcome()
        result = PASS if result1 == PASS and result2 == PASS else FAIL
        return result, f"{evidence}; {note1}; then /bsd again: {evidence2}; {note2}", first + shell.take()

    try:
        (result, note, detail), retried = twice(step, attempt)
    except GuestError as error:
        return run.report.add(step, FAIL, str(error), console_tail(run.boot_log) if run.boot_log else "")
    run.report.add(step, result, note + (f"; {retried}" if retried else ""), detail)


# ---- cell-model-replay (decision GV) -------------------------------------------

REPLAY_RESULT = re.compile(r"^RESULT replay: runs=(\d+), as the model says=(\d+), differ=(\d+), "
                           r"steps played=(\d+), answers compared=(\d+), seconds=(\d+)$", re.M)


def cell_model_replay(run):
    """Decision GV. A fixed file of runs of the cell model
    (docs/specs/cell-model/replay/gate) is played against the kernel:
    cell-replay.pl makes the system call each step of a run stands for and
    asks the kernel, after each, everything the model answers there. Every
    run must end as the model says. The control comes first: runs of the
    model with one rule changed on purpose, of which at least one must
    differ, or the comparison shows nothing. It is a boot of its own, on a
    new layer over the image: the test lowers the kernel's cap on the
    processes of a cell, which stays until the next boot."""
    step, home = "cell-model-replay", f"{TESTS}/cell-replay"
    run.report.begin(step)
    if not run.selected(step):
        return run.report.add(step, SKIP, NOT_SELECTED)
    if run.missing or not run.tools_ok:
        return run.report.add(step, SKIP, NO_IMAGE if run.missing else "host tools are missing (see preflight)")

    def play(shell, name, timeout):
        """(exit status, the RESULT line's six numbers or None, output)."""
        status, output = shell.out(f"(cd /tmp && exec perl {home}/cell-replay.pl {home}/cell-replay-agent "
                                   f"{home}/{name}) </dev/null 2>&1", timeout=timeout)
        found = REPLAY_RESULT.findall(output)
        return status, [int(n) for n in found[-1]] if found else None, output

    def attempt(suffix):
        vm, evidence, detail = boot_image(run, "replay" + suffix, fresh=True)
        shell = Shell(run, vm)
        shell.note(detail)
        checks = Checks(shell)
        try:
            status, output = shell.out(f"test -x {home}/cell-replay-agent && test -f {home}/cell-replay.pl && "
                                       f"grep -c '\"run\"' {home}/control.jsonl {home}/runs.jsonl")
            counts = dict(re.findall(r"/(\w+)\.jsonl:(\d+)$", output, re.M))
            if status != 0 or set(counts) != {"control", "runs"}:
                checks.bad(f"the replay, its agent or its runs are not in this image ({home}): {last_line(output)}")
            else:
                want_control, want_runs = int(counts["control"]), int(counts["runs"])
                status, got, output = play(shell, "control.jsonl", 1800)
                if got is None:
                    checks.bad(f"control: the replay of the changed model's runs gave no result "
                               f"(exit {status}: {last_line(output)})")
                else:
                    first = re.search(r"^DIFFERENCE, .*$", output, re.M)
                    checks.check(status == 1 and got[0] == want_control and got[2] >= 1 and bool(first),
                                 f"control: of {got[0]} runs of the model with a rule changed, {got[2]} differ "
                                 f"from the kernel (exit {status}; {first.group(0)[:160] if first else 'no DIFFERENCE line'})")
                status, got, output = play(shell, "runs.jsonl", 3600)
                if got is None:
                    checks.bad(f"the replay gave no result (exit {status}: {last_line(output)})")
                else:
                    first = re.search(r"^DIFFERENCE, .*$", output, re.M)
                    checks.check(status == 0 and got[0] == want_runs and got[1] == want_runs and got[2] == 0
                                 and not first,
                                 f"{got[1]} of {got[0]} runs of the model end as the model says: {got[3]} steps "
                                 f"played, {got[4]} answers compared, {got[5]} s (exit {status}"
                                 + (f"; {first.group(0)[:300]}" if first else "") + ")")
            checks.ok(f"halt -p ended QEMU after {halt(run, vm)} s")
        except GuestEnded as error:
            if error.reason:
                raise
            checks.bad(str(error))
        except GuestError as error:
            checks.bad(str(error))
        finally:
            vm.stop()
        result, note = checks.outcome()
        return result, f"{evidence}; {note}", shell.take()

    try:
        (result, note, detail), retried = twice(step, attempt)
    except GuestError as error:
        return run.report.add(step, FAIL, str(error), console_tail(run.boot_log) if run.boot_log else "")
    run.report.add(step, result, note + (f"; {retried}" if retried else ""), detail)


# ---- the end -----------------------------------------------------------------

def scrub_files(paths, secrets):
    """The secrets went out unlogged, at prompts that do not echo; if a guest
    echoed one all the same, take it out of the log and say so."""
    touched = []
    for path in paths:
        try:
            with open(path, "rb") as handle:
                data = handle.read()
        except OSError:
            continue
        scrubbed = data
        for secret in secrets:
            if len(secret) >= 4:
                scrubbed = scrubbed.replace(secret.encode(), b"<secret>")
        if scrubbed != data:
            with open(path, "wb") as handle:
                handle.write(scrubbed)
            touched.append(rel(path))
    return touched


def finish(run, interrupted):
    order = run.order()
    reason = interrupted or (f"not run: boot-test error in {run.error_step}" if run.error_step else "not run")
    for step in order:
        if not run.report.has(step):
            run.report.add(step, SKIP, reason)
    position = {step: index for index, step in enumerate(order)}
    rows = sorted(run.report.rows, key=lambda row: position.get(row[0], len(position)))
    touched = scrub_files(run.consoles, run.secrets)
    if not run.args.keep:
        shutil.rmtree(run.work, ignore_errors=True)
        try:
            os.rmdir(os.path.dirname(run.work))
        except OSError:
            pass
    if interrupted:
        code, meaning = 130, "interrupted"
    elif run.report.failed():
        code, meaning = 1, "a step failed"
    elif run.missing and run.needs_image():
        code, meaning = 2, "no step failed, but the image or its secrets are missing"
    elif run.report.skipped(bool(run.only)):
        skipped = run.report.skipped(bool(run.only))
        code, meaning = 3, (f"no step failed, but {len(skipped)} step(s) did not run: {', '.join(skipped)}"
                            + ("" if run.only else " (in a full run every step must run)"))
    elif run.only:
        code, meaning = 0, "partial run (--only): every selected step ran and passed; the others were not run"
    else:
        code, meaning = 0, "every step ran and passed"

    width = max(len(row[0]) for row in rows)
    table = [f"PukaraBSD alpha boot test, run {run.stamp}", "",
             f"{'step':<{width}}  result  reason or key evidence"]
    table += [f"{step:<{width}}  {result:<6}  {note}" for step, result, note in rows]
    table += ["", f"exit status {code}: {meaning}"]
    if touched:
        table.append(f"WARNING: a guest echoed a secret into {', '.join(touched)}; it was taken out of the log")
    table.append(f"details: {rel(run.summary)}")
    consoles = [rel(path) for path in run.consoles if os.path.exists(path)]
    if consoles:
        table.append("serial consoles: " + " ".join(consoles))
    if run.args.keep and os.path.isdir(run.work):
        table.append(f"kept: {rel(run.work)}")
    text = "\n".join(table) + "\n"
    details = [f"\n---- {step}\n{run.report.details[step]}" for step, _, _ in rows if step in run.report.details]
    os.makedirs(os.path.dirname(run.summary), exist_ok=True)
    with open(run.summary, "w", encoding="utf-8") as handle:
        handle.write(run.scrub(text + "\nDetails of each step: the commands run in the guest and what they "
                               "printed.\n" + "\n".join(details) + "\n"))
    print("\n" + run.scrub(text), end="", flush=True)
    return code


class Parser(argparse.ArgumentParser):
    def error(self, message):
        # Not argparse's 2: that status says the image is missing.
        self.print_usage(sys.stderr)
        self.exit(64, f"{self.prog}: error: {message}\n")


def parse_args():
    parser = Parser(
        prog="boot-test.sh",
        description="Boot the PukaraBSD alpha image under QEMU and run the acceptance checks over its "
                    "serial console. Builds nothing.")
    parser.add_argument("--keep", action="store_true",
                        help="keep build/work/boot-test/RUN (the overlay, the firmware variables and the "
                             "test disks of this run); the logs in build/logs are always kept")
    parser.add_argument("--only", action="append", default=[], metavar="STEP[,STEP]",
                        help="run only these steps (for development); 'gates' and 'prototypes' name all "
                             "of a kind")
    parser.add_argument("--timeout-scale", type=float, default=1.0, metavar="N",
                        help="multiply every timeout by N")
    args = parser.parse_args()
    only = set()
    for item in args.only:
        for name in item.split(","):
            name = name.strip()
            if name.endswith(".sh"):
                name = name[:-3]
            if not name:
                continue
            if name not in FIXED and name not in GROUPS and not re.fullmatch(r"(gate|prototype):[\w.-]+", name):
                parser.error(f"--only: no step called {name!r}")
            only.add(name)
    if args.only and not only:
        parser.error("--only: no step named")
    if not args.timeout_scale > 0:
        parser.error("--timeout-scale must be more than 0")
    args.only = only
    return args


def main():
    args = parse_args()
    run = Run(args)
    say(f"run {run.stamp}: details will be in {rel(run.summary)}")
    interrupted = None
    try:
        for phase in (preflight, secure_boot, session, base_kernel, etc_fail_closed, vexec_fail_closed,
                      kernel_log_rotation, cell_model_replay):
            try:
                phase(run)
            except Exception as error:
                # A fault of this script, not of the system under test: it
                # must not let the run pass.
                step = run.report.current or phase.__name__
                run.error_step = step
                for vm in run.guests:
                    vm.stop()
                if run.report.has(step):
                    # The step has its result; the fault came after it.
                    run.report.add("boot-test", FAIL, f"boot-test error after {step}: {error!r}",
                                   traceback.format_exc())
                else:
                    run.report.add(step, FAIL, f"boot-test error: {error!r}", traceback.format_exc())
    except KeyboardInterrupt:
        interrupted = "not run: the test was interrupted"
    finally:
        for vm in run.guests:
            vm.stop()
    sys.exit(finish(run, interrupted))


if __name__ == "__main__":
    main()
