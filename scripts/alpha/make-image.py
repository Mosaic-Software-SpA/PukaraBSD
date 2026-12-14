#!/usr/bin/env python3
# Make the PukaraBSD alpha disk image: an unattended, verified install of
# build/release with the root disk encrypted, under QEMU with UEFI Secure
# Boot (stages A3, A7 and A8 of docs/plans/alpha-pass.md).
#
#   make-image.py medium        the install medium, made from OpenBSD's
#                               verified install image in the builder guest:
#                               our sets, our install kernel and our signed
#                               boot loader in place of OpenBSD's; and a copy
#                               with one byte of the site set changed
#   make-image.py install       install from the medium onto a fresh disk
#                               image with Secure Boot on, then boot the disk
#                               once to a root shell
#   make-image.py check-tamper  stage A3's check: the installer must refuse
#                               the medium whose site set was changed
#   make-image.py check-upgrade decision GY: on a layer over the installed
#                               image, the installer must refuse to upgrade
#   make-image.py all           the four, in that order
#   --timeout-scale N           multiply every timeout by N
#   install --no-serial-console as on a machine without a serial console: the
#                               installer is told not to make com0 the
#                               default console, so it writes no
#                               /etc/boot.conf and install.site makes an empty
#                               one (decision GD). The image gets its own
#                               names, pukara-noserial*, beside the normal
#                               one, which stays as it is. Its kernel's
#                               console is the display unless "set tty com0"
#                               is typed at the boot loader's prompt, and
#                               there is no login on the serial line; the
#                               first boot is single-user (boot /bsd -s).
#                               scripts/alpha/boot-test-noserial.py tests it.
#
# medium leaves, in build/work/image/: install-pukara.img,
# install-pukara-tampered.img, medium.txt (what went onto them) and
# medium-out/ (what the job saw: listings, hashes, fsck, df).
#
# install leaves what the boot test relies on (keep these names):
#   build/images/pukara.qcow2      the installed disk
#   build/images/pukara-vars.fd    its UEFI variable store, made from
#                                  build/test-keys/OVMF_VARS.secboot.fd: our
#                                  test PK, KEK and db only, Secure Boot on.
#                                  The firmware and the installer add boot
#                                  entries to it, as on a real machine.
#   build/images/pukara-secrets/   root-password and passphrase, one line each
#   build/images/pukara-image.txt  key=value, written last: it exists only if
#                                  the disk installed, booted once to a root
#                                  shell, and no secret was found in a log
#
# The secrets never enter a log on purpose: the installer reads them from the
# response file and prints "<provided>", and the boot loader and login get
# them with the console log switched off around the send. Afterwards every
# console log of the run and every file under build/work/image/ is searched
# for them anyway.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import contextlib
import datetime
import glob
import hashlib
import os
import re
import secrets
import shutil
import struct
import subprocess
import sys
import tempfile
import time

# builder.py picks the builder image when it is imported. The medium job needs
# no compiled tree, so it runs over the clean builder unless told otherwise.
os.environ.setdefault("PUKARA_BUILDER", "clean")

import builder  # noqa: E402
import guest  # noqa: E402
from guest import Guest, GuestError  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
REL, SHORT, ARCH = builder.RELEASE, builder.SHORT, builder.ARCH
RELEASE_SETS = os.path.join(guest.BUILD, "release", REL, ARCH)
RELEASE_LOADER = os.path.join(guest.BUILD, "release", "efi", "BOOTX64.EFI")
KEYS = os.path.join(guest.BUILD, "test-keys")
PUB_NAME = "pukara-test-release.pub"
SECBOOT_VARS = os.path.join(KEYS, "OVMF_VARS.secboot.fd")
UPSTREAM_IMAGE = builder.INSTALL_IMAGE
LOCK = os.path.join(guest.ROOT, "upstream", "SHA256.lock")
JOB_SCRIPT = os.path.join(HERE, "jobs", "image-medium.sh")

WORK = os.path.join(guest.WORK, "image")
MEDIUM = os.path.join(WORK, "install-pukara.img")
TAMPERED = os.path.join(WORK, "install-pukara-tampered.img")
RECORD = os.path.join(WORK, "medium.txt")

DISK = os.path.join(guest.IMAGES, "pukara.qcow2")
VARS = os.path.join(guest.IMAGES, "pukara-vars.fd")
SECRETS_DIR = os.path.join(guest.IMAGES, "pukara-secrets")
IMAGE_TXT = os.path.join(guest.IMAGES, "pukara-image.txt")

# The answers about the console. Without the serial console the installer
# writes no /etc/boot.conf and leaves the serial line without a login.
CONSOLE_ANSWERS = "Change the default console to com0 = yes\nWhich speed should com0 use = 115200\n"
NO_SERIAL_ANSWERS = "Change the default console to com0 = no\n"
NO_SERIAL_MADE = "install.site: an empty /etc/boot.conf made"

SITE = f"site{SHORT}.tgz"
DISK_SIZE = "24G"
HOSTNAME = "pukara"
# The boot test boots the image like this (pukara-image.txt says so), and so
# does the first boot here.
MEMORY, SMP = "4G", 4
# The installer installs bsd.mp, the kernel the image runs, only on a machine
# with more than one processor (install.sub adds it to the sets if NCPU > 1).
INSTALL_MEMORY, INSTALL_SMP = "2G", 2
SETNAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,63}")

SCALE = 1.0
TIMINGS = []     # (what, seconds)
INCIDENTS = []   # QEMU aborts that were retried
RUN_LOGS = []    # console logs written by this run
GUEST_NAMES = [] # the guests it ran (their files in build/logs/ start so)


def timeout(seconds):
    return max(1, int(seconds * SCALE))


def say(message):
    print(f"make-image.py: {message}", flush=True)


def fail(message):
    print(f"make-image.py: {message}", file=sys.stderr, flush=True)
    sys.exit(1)


@contextlib.contextmanager
def timed(what):
    started = time.time()
    try:
        yield
    finally:
        TIMINGS.append((what, time.time() - started))
        say(f"{what}: {time.time() - started:.0f} s")


def utc_now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def signify():
    return (shutil.which("signify-openbsd") or shutil.which("signify")
            or fail("signify is missing (Debian package signify-openbsd)"))


def remove(*paths):
    for path in paths:
        if os.path.isdir(path) and not os.path.islink(path):
            shutil.rmtree(path, ignore_errors=True)
        elif os.path.lexists(path):
            os.remove(path)


def write_private(path, text):
    """A file only its owner can read, from its first byte on."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as handle:
        handle.write(text)


def read_record(path):
    values = {}
    with open(path) as handle:
        for line in handle:
            key, sep, value = line.rstrip("\n").partition("=")
            if sep:
                values[key] = value
    return values


def write_record(path, pairs):
    tmp = path + ".tmp"
    with open(tmp, "w") as handle:
        handle.write("".join(f"{key}={value}\n" for key, value in pairs))
    os.replace(tmp, path)


def locked(key):
    with open(LOCK) as handle:
        for line in handle:
            parts = line.split()
            if len(parts) == 2 and parts[1] == key:
                return parts[0]
    fail(f"{key} is not in upstream/SHA256.lock: run fetch-release.sh install")


# ---- the console ------------------------------------------------------------

ESCAPE = re.compile(rb"\x1b\[[0-9;?=]*[A-Za-z]")


def screen_lines(data):
    """What a person at the console would have read: terminal escapes taken
    out, and of a line redrawn with carriage returns (ftp's progress meter)
    only what was left on it at the end."""
    text = ESCAPE.sub(b"", data).decode("utf-8", "replace")
    lines = []
    for line in text.replace("\r\n", "\n").split("\n"):
        parts = [part for part in line.split("\r") if part.strip()]
        if parts:
            lines.append(parts[-1].rstrip())
    return lines


def qemu_abort(vm):
    """How QEMU crashed under the guest, or None if it did not: still running
    (a timeout is the guest's doing), or ended on its own (the guest powered
    off or rebooted). Its multi-threaded emulation occasionally fails an
    assertion on this host (iotlb_to_section, msix_table_mmio_read) while
    the guest probes its disks; QEMU's messages arrive on the same terminal
    as the console, so they are in the console log."""
    if vm.child is None or vm.child.isalive():
        return None
    try:
        with open(vm.log_path, "rb") as handle:
            handle.seek(0, os.SEEK_END)
            handle.seek(max(0, handle.tell() - 16384))
            tail = handle.read().decode("utf-8", "replace")
    except OSError:
        tail = ""
    for line in reversed(tail.replace("\r", "\n").split("\n")):
        if "Assertion" in line:
            return line.strip()
    # isalive() reaped QEMU, so pexpect knows how it ended.
    if vm.child.signalstatus:
        return f"killed by signal {vm.child.signalstatus}"
    return None


@contextlib.contextmanager
def running(vm):
    """Start vm, note in any GuestError whether QEMU itself crashed, and
    always stop it."""
    RUN_LOGS.append(vm.log_path)
    GUEST_NAMES.append(vm.name)
    vm.start()
    try:
        yield vm
    except GuestError as error:
        error.qemu_abort = qemu_abort(vm)
        raise
    finally:
        vm.stop()


def twice(what, attempt):
    """attempt(1), and attempt(2) if QEMU itself died under the first: an
    emulator failure, not the guest's. Anything else, or a second abort, is
    final."""
    try:
        return attempt(1)
    except GuestError as error:
        reason = getattr(error, "qemu_abort", None)
        if not reason:
            raise
        INCIDENTS.append(f"{what}: QEMU aborted ({reason}); retried once")
        say(f"{what}: QEMU aborted ({reason}); retrying once")
        return attempt(2)


def attempt_name(name, number):
    """Each attempt keeps its own console log."""
    return name if number == 1 else f"{name}-retry"


def send_secret(vm, text):
    """Send a passphrase or a password so that it reaches no log. pexpect logs
    what is sent through two attributes, `logfile` (both directions; what
    guest.py used) and `logfile_send`; both are cleared around the send and
    restored after. Nothing is read in between, so nothing the guest prints
    goes unlogged. Only for prompts that do not echo (the boot loader's
    Passphrase:, login's Password:), and only once QEMU has put its terminal
    in raw mode: until then the terminal itself would echo the secret into
    what is read."""
    child = vm.child
    if child.getecho():
        raise GuestError(f"{vm.name}: the terminal to QEMU echoes; secret not sent")
    saved = child.logfile, child.logfile_send
    child.logfile = child.logfile_send = None
    try:
        child.send(text.encode())
    finally:
        child.logfile, child.logfile_send = saved
    # A mark in the log where the secret went, once even if both attributes
    # name the same file.
    for log in {id(f): f for f in saved if f is not None}.values():
        log.write(b"<secret, not logged>")
        log.flush()


def capture(vm, command, wait=120):
    """Run command at the 'PKR> ' prompt; return (exit status, its output).
    The start marker is typed with quotes inside, so that the guest's echo
    of the typed line does not match it."""
    vm.sendline("echo PKR''BEGIN; " + command + "; echo PKRSTATUS=$?=")
    vm.expect(rb"PKRBEGIN\r*\n", timeout=timeout(wait))
    vm.expect(rb"PKRSTATUS=(\d+)=", timeout=timeout(wait))
    status = int(vm.child.match.group(1))
    text = vm.child.before.decode("utf-8", "replace").replace("\r", "")
    vm.shell_prompt(timeout=timeout(60))
    return status, text


def installer_shell(vm):
    """From power-on to a shell in the install ramdisk, as
    builder.installer_shell does it, with every wait scaled and a refusal by
    Secure Boot recognized at once instead of after the timeout."""
    if vm.expect([r"boot> ", r"Access Denied"], timeout=timeout(600)) == 1:
        raise GuestError(f"{vm.name}: the firmware refused the boot loader; see {vm.log_path}")
    # Any key stops the loader's five-second countdown.
    vm.loader_line("set tty com0")
    vm.expect(r"boot> ", timeout=timeout(60))
    # Typed until the loader shows it: keys were lost here on a busy host,
    # and the loader then waited for the rest of the word.
    vm.loader_line("boot")
    vm.expect(r"\(I\)nstall, \(U\)pgrade, \(A\)utoinstall or \(S\)hell\? ", timeout=timeout(900))
    vm.sendline("s")
    vm.expect(r"# ", timeout=timeout(60))
    # Plain line input: the ramdisk shell's editing mode redraws long lines.
    vm.sendline("set +o emacs; PS1='PKR''> '")
    vm.shell_prompt(timeout=timeout(60))


# ---- the release, as it goes onto the medium --------------------------------

def snapshot_release(dest):
    """Copy build/release's set directory, its signed boot loader and our
    public key into dest, and check the copy as the installer and the
    firmware will check it: SHA256.sig verifies under the test key and holds
    exactly SHA256, which names exactly the sets that are there, each with its
    hash; the loader verifies against our db certificate. make-release.py may
    rewrite build/release at any time (it deletes it first), so from here on
    only the copy is used. Returns ({set: sha256}, the loader's sha256)."""
    again = ("build/release is incomplete, or changed while it was copied: "
             "run make-release.py, or wait for the run in progress, and try again")
    if not os.path.isdir(RELEASE_SETS):
        fail(f"{RELEASE_SETS} is missing: run make-release.py")
    names = sorted(os.listdir(RELEASE_SETS))
    for name in names:
        source = os.path.join(RELEASE_SETS, name)
        if not SETNAME.fullmatch(name) or os.path.islink(source) or not os.path.isfile(source):
            fail(f"{source} is not a plain file with a plain name")
        shutil.copyfile(source, os.path.join(dest, name))
    for source, name in ((RELEASE_LOADER, "BOOTX64.EFI"), (os.path.join(KEYS, PUB_NAME), PUB_NAME)):
        if not os.path.isfile(source):
            fail(f"{source} is missing")
        shutil.copyfile(source, os.path.join(dest, name))

    if "SHA256" not in names or "SHA256.sig" not in names:
        fail(f"{RELEASE_SETS} has no SHA256 or SHA256.sig; {again}")
    with tempfile.TemporaryDirectory(prefix="verify-", dir=WORK) as scratch:
        message = os.path.join(scratch, "SHA256")
        result = subprocess.run([signify(), "-V", "-q", "-e", "-p", os.path.join(dest, PUB_NAME),
                                 "-x", os.path.join(dest, "SHA256.sig"), "-m", message],
                                capture_output=True, text=True)
        if result.returncode != 0:
            fail(f"SHA256.sig does not verify under {PUB_NAME}: {result.stderr.strip()}; {again}")
        with open(message, "rb") as handle:
            signed = handle.read()
    with open(os.path.join(dest, "SHA256"), "rb") as handle:
        if handle.read() != signed:
            fail(f"SHA256 is not the list signed in SHA256.sig; {again}")
    sets = {}
    for line in signed.decode("utf-8", "replace").splitlines():
        match = re.fullmatch(r"SHA256 \(([^()/ ]+)\) = ([0-9a-f]{64})", line)
        if not match or not SETNAME.fullmatch(match.group(1)) or match.group(1) in sets:
            fail(f"SHA256.sig: a line not in the installer's format: {line!r}")
        sets[match.group(1)] = match.group(2)
    if sorted(list(sets) + ["SHA256", "SHA256.sig"]) != names:
        fail(f"{RELEASE_SETS} holds {names}, the signed list names {sorted(sets)}; {again}")
    for name, want in sets.items():
        if sha256_file(os.path.join(dest, name)) != want:
            fail(f"{name} does not have the hash SHA256.sig names; {again}")
    for name in ("bsd", "bsd.mp", "bsd.rd", SITE):
        if name not in sets:
            fail(f"the release has no {name}")
    result = subprocess.run(["sbverify", "--cert", os.path.join(KEYS, "db.crt"),
                             os.path.join(dest, "BOOTX64.EFI")], capture_output=True, text=True)
    if result.returncode != 0:
        fail(f"{RELEASE_LOADER} does not verify against db.crt: {(result.stdout + result.stderr).strip()}")
    return sets, sha256_file(os.path.join(dest, "BOOTX64.EFI"))


def esp_files(image):
    """The files on an image's EFI system partition, read with mtools (read
    only, a second implementation beside OpenBSD's): {path in lower case:
    sha256}. The partition is the MBR's entry of type 0xEF."""
    with open(image, "rb") as handle:
        mbr = handle.read(512)
    if mbr[510:512] != b"\x55\xaa":
        fail(f"{image}: no MBR")
    starts = [struct.unpack_from("<I", mbr, 446 + 16 * i + 8)[0]
              for i in range(4) if mbr[446 + 16 * i + 4] == 0xEF]
    if len(starts) != 1:
        fail(f"{image}: not one EFI system partition in the MBR")
    spec = f"{image}@@{starts[0] * 512}"
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    listing = subprocess.run(["mdir", "-i", spec, "-/", "-b", "::"], capture_output=True, text=True, env=env)
    if listing.returncode != 0:
        fail(f"{image}: mdir failed: {listing.stderr.strip()}")
    files = {}
    for line in listing.stdout.splitlines():
        line = line.strip()
        if not line or line.endswith("/"):
            continue
        data = subprocess.run(["mcopy", "-i", spec, line, "-"], capture_output=True, env=env)
        if data.returncode != 0:
            fail(f"{image}: mcopy {line} failed: {data.stderr.decode(errors='replace').strip()}")
        files[line.lower()] = hashlib.sha256(data.stdout).hexdigest()
    return files


def sha256_listing(path):
    """{path: sha256} from the output of OpenBSD's sha256(1)."""
    hashes = {}
    with open(path) as handle:
        for line in handle:
            match = re.fullmatch(r"SHA256 \((.+)\) = ([0-9a-f]{64})", line.strip())
            if not match:
                fail(f"{path}: not a line of sha256 output: {line.strip()!r}")
            hashes[match.group(1)] = match.group(2)
    return hashes


def check_image_listing(out, name, expected_sets, ramdisk, loader):
    """What the job found on one image after its work, against what should be
    there: the set directory holds exactly the release's files, /bsd and
    /bsd.rd are our bsd.rd, the EFI system partition holds only our loader."""
    a = sha256_listing(os.path.join(out, name, "sha256-a.txt"))
    prefix = f"./{REL}/{ARCH}/"
    found = {path[len(prefix):]: digest for path, digest in a.items() if path.startswith(prefix)}
    if found != expected_sets:
        wrong = sorted(set(found.items()) ^ set(expected_sets.items()))
        fail(f"{name}: the set directory is not the release's: {wrong}")
    for path in ("./bsd", "./bsd.rd"):
        if a.get(path) != ramdisk:
            fail(f"{name}: {path[1:]} is not our bsd.rd")
    others = sorted(p for p in a if not p.startswith(prefix) and p not in ("./bsd", "./bsd.rd"))
    i = sha256_listing(os.path.join(out, name, "sha256-i.txt"))
    esp = {path.lower(): digest for path, digest in i.items()}
    if esp != {"./efi/boot/bootx64.efi": loader}:
        fail(f"{name}: the EFI system partition holds {sorted(i)}, not only our loader")
    return others


# ---- the builder job -----------------------------------------------------------

def builder_job(name, job_dir, out_dir, extra_disks, memory="2G", smp=2):
    """Run job_dir/job.sh in the builder guest as `builder.py job` does (the
    guest's rc.local runs it at boot and powers off), except that the
    handover disks stay under build/work/image/, the extra disks are attached
    read-write as sd3, sd4, ..., everything is removed afterwards whatever
    happens, and the status is returned. Returns (status, console log)."""
    files = {entry: os.path.join(job_dir, entry) for entry in sorted(os.listdir(job_dir))
             if os.path.isfile(os.path.join(job_dir, entry))}
    in_disk = os.path.join(WORK, name + "-in.img")
    out_disk = os.path.join(WORK, name + "-out.img")
    layer_name = f"tmp-{name}-{os.getpid()}"
    remove(os.path.join(guest.IMAGES, f"{builder.BUILDER_NAME}-{layer_name}.qcow2"))
    system_disk = None
    try:
        guest.tar_to_disk(in_disk, files)
        guest.blank_disk(out_disk, 32)
        system_disk = builder.layer(layer_name)
        disks = [(system_disk, "qcow2", False), (in_disk, "raw", True), (out_disk, "raw", False)]
        disks += [(path, "raw", False) for path in extra_disks]
        vm = Guest(f"{builder.BUILDER_NAME}-{name}", disks, memory=memory, smp=smp)
        with running(vm):
            vm.expect(r"PKR-JOB-START", timeout=timeout(1800))
            vm.expect(rb"PKR-JOB-END status=(\d+)", timeout=timeout(3600))
            status = int(vm.child.match.group(1))
            vm.wait_exit(timeout(600))
        shutil.rmtree(out_dir, ignore_errors=True)
        guest.tar_from_disk(out_disk, out_dir)
        return status, vm.log_path
    finally:
        remove(in_disk, out_disk)
        if system_disk:
            remove(system_disk)


# ---- medium ---------------------------------------------------------------------

def medium(args):
    os.makedirs(WORK, exist_ok=True)
    job_dir = os.path.join(WORK, "medium-job")
    out_dir = os.path.join(WORK, "medium-out")
    parts = [MEDIUM + ".part", TAMPERED + ".part"]
    remove(job_dir, out_dir, *parts)
    try:
        with timed("medium: checks on the host"):
            result = subprocess.run([os.path.join(HERE, "fetch-release.sh"), "--offline", "install"],
                                    capture_output=True, text=True)
            if result.returncode != 0:
                fail(f"{UPSTREAM_IMAGE} does not verify: {result.stderr.strip()}")
            say(result.stderr.strip())
            image_hash = locked(f"{REL}/{ARCH}/install{SHORT}.img")
            os.makedirs(job_dir)
            sets, loader = snapshot_release(job_dir)
            say(f"release: {len(sets)} sets, SHA256.sig verifies under {PUB_NAME}, "
                f"every hash matches; the loader verifies against db.crt")
            shutil.copyfile(JOB_SCRIPT, os.path.join(job_dir, "job.sh"))
            with open(os.path.join(job_dir, "job.conf"), "w") as handle:
                handle.write(f"REL={REL}\nARCH={ARCH}\nSETS='{' '.join(sorted(sets))}'\n"
                             f"TAMPER={SITE}\nKEY_NAME={PUB_NAME}\n")

        def attempt(number):
            # Fresh copies each time: an aborted job may have half done its work.
            for part in parts:
                shutil.copyfile(UPSTREAM_IMAGE, part)
                if sha256_file(part) != image_hash:
                    fail(f"{part}: the copy of {UPSTREAM_IMAGE} does not have its verified hash")
            return builder_job(attempt_name("image-medium", number), job_dir, out_dir, parts)

        with timed("medium: builder job"):
            try:
                status, log = twice("medium job", attempt)
            except GuestError as error:
                fail(str(error))
        job_log = os.path.join(out_dir, "job.log")
        if status != 0:
            tail = open(job_log, errors="replace").read()[-3000:] if os.path.exists(job_log) else ""
            fail(f"the medium job exited {status}; console log {log}\n{tail}")

        with timed("medium: checks of the result"):
            tamper = read_record(os.path.join(out_dir, "tamper.txt"))
            listed = dict(sets)
            for name in ("SHA256", "SHA256.sig"):
                listed[name] = sha256_file(os.path.join(job_dir, name))
            others = check_image_listing(out_dir, "medium", listed, sets["bsd.rd"], loader)
            damaged = dict(listed, **{SITE: tamper.get("sha256_after")})
            if (tamper.get("sha256_before") != sets[SITE] or not tamper.get("sha256_after")
                    or tamper["sha256_after"] == sets[SITE]):
                fail(f"tamper.txt does not record a changed {SITE}: {tamper}")
            check_image_listing(out_dir, "tampered", damaged, sets["bsd.rd"], loader)
            for part in parts:
                if esp_files(part) != {"::/efi/boot/bootx64.efi": loader}:
                    fail(f"{part}: mtools does not find exactly our loader on the EFI system partition")
            hashes = [sha256_file(part) for part in parts]
            os.replace(parts[0], MEDIUM)
            os.replace(parts[1], TAMPERED)
    finally:
        remove(job_dir, *parts)

    write_record(RECORD, [
        ("release_sha256_sig", listed["SHA256.sig"]),
        ("kernel_sha256", sets["bsd.mp"]),
        ("base_kernel_sha256", sets["bsd"]),
        ("ramdisk_sha256", sets["bsd.rd"]),
        ("loader_sha256", loader),
        ("site_set", SITE),
        ("medium_sha256", hashes[0]),
        ("tampered_sha256", hashes[1]),
        ("tamper_offset", tamper["offset"]),
        ("tamper_byte_before", tamper["byte_before"]),
        ("tamper_byte_after", tamper["byte_after"]),
        ("tamper_sha256_before", tamper["sha256_before"]),
        ("tamper_sha256_after", tamper["sha256_after"]),
        ("upstream_image_sha256", image_hash),
        ("created", utc_now()),
    ] + [(f"set.{name}", sets[name]) for name in sorted(sets)])

    out = os.path.join(out_dir, "medium")
    for name in ("boot.conf", "a-after.txt", "df-a.txt", "esp-after.txt", "df-i.txt", "signify-check.txt"):
        print(f"--- medium: {name}")
        print(open(os.path.join(out, name), errors="replace").read().rstrip())
    print("--- tampered: signify-check.txt")
    print(open(os.path.join(out_dir, "tampered", "signify-check.txt"), errors="replace").read().rstrip())
    say(f"tampered: byte {tamper['offset']} of {tamper['file']} changed from {tamper['byte_before']} "
        f"to {tamper['byte_after']}; sha256 {tamper['sha256_before']} -> {tamper['sha256_after']}")
    say(f"other files on partition a, unchanged from OpenBSD's image: {' '.join(p[1:] for p in others)}")
    say(f"medium:   {MEDIUM} ({hashes[0]})")
    say(f"tampered: {TAMPERED} ({hashes[1]})")
    say(f"listings, hashes, fsck and df of both: {out_dir}; console log {log}")


# ---- install ----------------------------------------------------------------------

def response_file(password, passphrase, serial=True):
    """The answers, keyed by the start of each question (install.sub matches a
    key against the question, case-blind, at word boundaries; each line
    answers once, so the layout question that comes twice has two lines). A
    question without a line gets its default. There is deliberately no line
    for "Continue without verification" or for a failed checksum: our
    installer no longer asks, and OpenBSD's would take its default, no."""
    return f"""\
System hostname = {HOSTNAME}
Password for root account = {password}
Public ssh key for root account = none
Start sshd(8) by default = no
Do you expect to run the X Window System = no
Do you want the X Window System to be started by xenodm = no
{CONSOLE_ANSWERS if serial else NO_SERIAL_ANSWERS}Setup a user = no
What timezone are you in = UTC
Which disk is the root disk = sd0
Encrypt the root disk with a (p)assphrase or (k)eydisk = p
New passphrase = {passphrase}
Use (W)hole disk MBR, whole disk (G)PT or (E)dit = gpt
Use (W)hole disk MBR, whole disk (G)PT or (E)dit = gpt
Use (A)uto layout, (E)dit auto layout, or create (C)ustom layout = a
Location of sets = disk
Is the disk partition already mounted = no
Which disk contains the install media = sd1
Which sd1 partition has the install sets = a
Pathname to the sets = {REL}/{ARCH}
INSTALL.{ARCH} not found. Use sets found here anyway = yes
Set name(s) = +site*
"""


def handover_disk(work, password, passphrase, serial=True):
    """The response file on a small raw disk, as builder.py hands it over.
    Both hold the secrets: owner-only, and removed after the install."""
    os.makedirs(work, mode=0o700)
    conf = os.path.join(work, "install.conf")
    write_private(conf, response_file(password, passphrase, serial))
    disk = os.path.join(work, "handover.img")
    old = os.umask(0o077)
    try:
        guest.tar_to_disk(disk, {"install.conf": conf}, size_mb=8)
    finally:
        os.umask(old)
    return disk


def check_medium(path, want):
    if not os.path.exists(path):
        fail(f"{path} is missing: run make-image.py medium")
    if sha256_file(path) != want:
        fail(f"{path} is not the medium {RECORD} describes: run make-image.py medium again")


def run_installer(name, target, vars_path, medium_path, handover, after):
    """Boot the medium with Secure Boot on, run the installer unattended from
    the response file, run after(vm, status) at the shell the installer
    returns to (the new system is still mounted on /mnt), then reboot, which
    ends QEMU (-no-reboot; the ramdisk kernel does not power off). Returns
    (the installer's exit status, everything it printed, what after
    returned, the disks the ramdisk saw)."""
    vm = Guest(name, [(target, "qcow2", False), (medium_path, "raw", True), (handover, "raw", True)],
               memory=INSTALL_MEMORY, smp=INSTALL_SMP, uefi_vars=vars_path, secure_boot=True, boot_disk=1)
    with running(vm):
        installer_shell(vm)
        _, disks = capture(vm, "sysctl -n hw.disknames")
        vm.must("cd /dev && sh MAKEDEV sd2 && cd /", timeout=timeout(120))
        # The response file holds the secrets: root only, in the ramdisk's memory.
        vm.must("mkdir -p /tmp/j && tar xf /dev/rsd2c -C /tmp/j && chmod 600 /tmp/j/*", timeout=timeout(120))
        vm.sendline("install -af /tmp/j/install.conf; echo PKRINSTALL=$?=")
        vm.expect(rb"PKRINSTALL=(\d+)=", timeout=timeout(3600))
        status = int(vm.child.match.group(1))
        printed = vm.child.before
        vm.shell_prompt(timeout=timeout(60))
        extra = after(vm, status)
        vm.sendline("reboot")
        vm.wait_exit(timeout(600))
    return status, printed, extra, disks.strip()


INSTALL_EVIDENCE = re.compile(
    r"Verifying |Signature Verified|Installing |Checksum test|unverified|<provided>|"
    r"Encrypt the root|crypto chunk|root disk sd|SR CRYPTO|Use \(W\)hole|GPT partition|Set name|"
    r"INSTALL\.|Multiprocessor|Relinking|install\.site|CONGRATULATIONS|signify")


def after_install(vm, status):
    """The new system, still mounted on /mnt in the ramdisk (which has no
    find, sort or awk): its kernels, softraid volume, boot.conf, daemons, and
    the boot loader on its EFI system partition."""
    if status != 0:
        return None
    checks = []
    # Short lines: the shell reads them through the terminal's line buffer.
    for command in (
            "test -x /mnt/bin/ksh && echo installed",
            "bioctl softraid0",
            "disklabel sd0",
            "ls -lo /mnt/bsd /mnt/bsd.base /mnt/bsd.rd",
            "sha256 /mnt/bsd /mnt/bsd.base /mnt/bsd.rd",
            "cat /mnt/etc/boot.conf",
            "cat /mnt/etc/rc.conf.local",
            # The EFI system partition of the disk, partition type MSDOS.
            "p=$(disklabel sd0 | sed -n 's/^  \\([a-p]\\): .*MSDOS.*/\\1/p'); echo sd0$p",
            "mkdir -p /tmp/esp && mount -t msdos -o ro /dev/sd0$p /tmp/esp",
            "ls -lR /tmp/esp; sha256 /tmp/esp/efi/*/*",
            "umount /tmp/esp",
            "sync"):
        checks.append((command,) + capture(vm, command, wait=300))
    return checks


def first_boot(name, passphrase, password):
    """Boot the installed disk once, alone, with Secure Boot on: unlock the
    root volume at the boot loader's prompt, let it boot /bsd, log in as
    root, record a few facts, power off. Returns [(command, status, output)]
    and the times to the passphrase prompt and to login."""
    vm = Guest(name, [(DISK, "qcow2", False)], memory=MEMORY, smp=SMP,
               uefi_vars=VARS, secure_boot=True, boot_disk=0)
    started = time.time()
    with running(vm):
        found = vm.expect([r"Passphrase: ", r"Access Denied", r"boot> "], timeout=timeout(900))
        if found == 1:
            raise GuestError(f"{name}: the firmware refused the installed boot loader; see {vm.log_path}")
        if found == 2:
            raise GuestError(f"{name}: the boot loader did not ask for a passphrase; see {vm.log_path}")
        to_passphrase = time.time() - started
        send_secret(vm, passphrase + "\r")
        found = vm.expect([r"booting \S+:/bsd", r"incorrect passphrase", r"aborting"], timeout=timeout(900))
        if found != 0:
            raise GuestError(f"{name}: the boot loader did not accept the passphrase; see {vm.log_path}")
        # "panic: " at the start of a line is the kernel's; /etc/rc prints
        # "ddb.panic: 1 -> 0" when it applies sysctl.conf, which is not one.
        found = vm.expect([r"[\r\n]login: ", r"[\r\n]panic: ", r"ddb\{\d+\}> ", r"root device",
                           r"Enter pathname of shell"], timeout=timeout(1800))
        if found != 0:
            raise GuestError(f"{name}: the system did not come up to login; see {vm.log_path}")
        to_login = time.time() - started
        vm.sendline("root")
        vm.expect(r"Password:", timeout=timeout(120))
        send_secret(vm, password + "\r")
        found = vm.expect([rb"Login incorrect", rb"TERM = \(\S*\) ", rb"# "], timeout=timeout(300))
        if found == 0:
            raise GuestError(f"{name}: root's password was refused; see {vm.log_path}")
        if found == 1:
            # root's .profile runs tset, which asks when the terminal type
            # is unknown: its default is fine on a serial console.
            vm.sendline("")
            vm.expect(rb"# ", timeout=timeout(120))
        vm.sendline("set +o emacs; PS1='PKR''> '")
        vm.shell_prompt(timeout=timeout(120))
        facts = []
        # The brief's commands, and the hashes of the kernels the system
        # booted from, to compare with pukara-image.txt.
        for command in ("uname -a", "sysctl -n kern.version", "ls -lo /bsd /bsd.base",
                        "rcctl get sshd flags", "bioctl softraid0", "mount", "sha256 /bsd /bsd.base"):
            facts.append((command,) + capture(vm, command, wait=300))
        vm.sendline("halt -p")
        vm.wait_exit(timeout(600))
    return facts, to_passphrase, to_login


def find_secrets(paths, named):
    """[(path, which secret)] for every file that holds a secret. Files are
    read in blocks that overlap, so that a secret split between two blocks is
    found too. The secrets themselves are never printed."""
    needles = [(name, value.encode()) for name, value in named.items()]
    overlap = max(len(value) for _, value in needles) - 1
    found = []
    for path in paths:
        hits = set()
        try:
            with open(path, "rb") as handle:
                tail = b""
                for block in iter(lambda: handle.read(1 << 22), b""):
                    window = tail + block
                    hits.update(name for name, value in needles if value in window)
                    tail = window[-overlap:]
        except OSError as error:
            found.append((path, f"(unreadable: {error.strerror})"))
            continue
        found += [(path, name) for name in sorted(hits)]
    return found


def hygiene(named):
    """Every console log this run wrote (and any other file in build/logs/
    named after one of its guests), and every file left under
    build/work/image/, searched for the secrets."""
    logs = set(path for path in RUN_LOGS if os.path.exists(path))
    for name in GUEST_NAMES:
        logs.update(glob.glob(os.path.join(guest.LOGS, glob.escape(name) + ".*")))
    paths = sorted(logs)
    for directory, _, names in os.walk(WORK):
        paths += [os.path.join(directory, name) for name in sorted(names)]
    found = find_secrets(paths, named)
    if found:
        for path, name in found:
            print(f"make-image.py: the {name} is in {path}", file=sys.stderr)
        fail("a secret reached a file it must not be in (the files are named above; "
             "the secret is not printed)")
    say(f"secrets: neither secret is in any of {len(paths)} files: {len(logs)} in build/logs/ "
        f"({', '.join(sorted(os.path.basename(p) for p in logs))}), the rest under {WORK}")


def print_lines(title, lines):
    print(f"--- {title}")
    for line in lines:
        print(f"    {line}")


def no_serial_names():
    """--no-serial-console: the image and its files under their own names."""
    global DISK, VARS, SECRETS_DIR, IMAGE_TXT
    DISK = os.path.join(guest.IMAGES, "pukara-noserial.qcow2")
    VARS = os.path.join(guest.IMAGES, "pukara-noserial-vars.fd")
    SECRETS_DIR = os.path.join(guest.IMAGES, "pukara-noserial-secrets")
    IMAGE_TXT = os.path.join(guest.IMAGES, "pukara-noserial-image.txt")


def first_boot_single(name, passphrase):
    """The first boot of a --no-serial-console image: there is no login on
    the serial line, so the boot loader is told to use it as the console
    ("set tty com0") and to boot single-user (boot -s), where a root shell
    comes without a password. Returns what first_boot returns, the second
    time being the one to the shell."""
    vm = Guest(name, [(DISK, "qcow2", False)], memory=MEMORY, smp=SMP,
               uefi_vars=VARS, secure_boot=True, boot_disk=0)
    started = time.time()
    with running(vm):
        found = vm.expect([r"Passphrase: ", r"Access Denied", r"boot> "], timeout=timeout(900))
        if found == 1:
            raise GuestError(f"{name}: the firmware refused the installed boot loader; see {vm.log_path}")
        if found == 2:
            raise GuestError(f"{name}: the boot loader did not ask for a passphrase; see {vm.log_path}")
        to_passphrase = time.time() - started
        send_secret(vm, passphrase + "\r")
        found = vm.expect([r"boot> ", r"incorrect passphrase", r"booting \S+:"], timeout=timeout(900))
        if found != 0:
            raise GuestError(f"{name}: no boot> after the passphrase (an empty boot.conf boots only after "
                             f"its countdown); see {vm.log_path}")
        vm.loader_line("set tty com0")
        vm.expect(r"boot> ", timeout=timeout(60))
        vm.loader_line("boot /bsd -s")
        found = vm.expect([r"Enter pathname of shell", r"[\r\n]panic: ", r"ddb\{\d+\}> ", r"root device"],
                          timeout=timeout(1800))
        if found != 0:
            raise GuestError(f"{name}: the system did not come up to the single-user shell; see {vm.log_path}")
        to_shell = time.time() - started
        vm.sendline("")
        vm.expect(rb"# ", timeout=timeout(120))
        vm.sendline("set +o emacs; PS1='PKR''> '")
        vm.shell_prompt(timeout=timeout(120))
        facts = []
        for command in ("uname -a", "sysctl -n kern.version", "ls -lo /bsd /bsd.base /etc/boot.conf",
                        "grep -E '^(console|tty00|ttyC0)' /etc/ttys", "sha256 /bsd /bsd.base"):
            facts.append((command,) + capture(vm, command, wait=300))
        vm.sendline("halt -p")
        vm.wait_exit(timeout(600))
    return facts, to_passphrase, to_shell


def install(args):
    serial = not args.no_serial_console
    if not serial:
        no_serial_names()
    if not os.path.exists(RECORD):
        fail(f"{RECORD} is missing: run make-image.py medium")
    record = read_record(RECORD)
    with timed("install: checks of the medium"):
        check_medium(MEDIUM, record["medium_sha256"])
        # The image is made from the medium; pukara-image.txt describes what is
        # on it. Say so if build/release has moved on since.
        for key, name in (("release_sha256_sig", "SHA256.sig"), ("kernel_sha256", "bsd.mp"),
                          ("base_kernel_sha256", "bsd"), ("ramdisk_sha256", "bsd.rd")):
            path = os.path.join(RELEASE_SETS, name)
            if not os.path.exists(path) or sha256_file(path) != record[key]:
                say(f"note: build/release/{REL}/{ARCH}/{name} is no longer the one on the medium; "
                    f"make-image.py medium would take the new one")

    # A fresh image. The old one goes first, pukara-image.txt before anything
    # else, so that no half-made image is ever taken for a finished one.
    remove(IMAGE_TXT, IMAGE_TXT + ".tmp", DISK, VARS, SECRETS_DIR)
    password, passphrase = secrets.token_urlsafe(18), secrets.token_urlsafe(18)
    os.makedirs(SECRETS_DIR, mode=0o700)
    os.chmod(SECRETS_DIR, 0o700)
    write_private(os.path.join(SECRETS_DIR, "root-password"), password + "\n")
    write_private(os.path.join(SECRETS_DIR, "passphrase"), passphrase + "\n")
    named = {"root password": password, "passphrase": passphrase}
    work = os.path.join(WORK, "install" if serial else "install-noserial")
    remove(work)
    handover = handover_disk(work, password, passphrase, serial)

    def attempt(number):
        # A fresh disk and variable store each time.
        remove(DISK, VARS)
        guest.make_disk(DISK, DISK_SIZE)
        shutil.copyfile(SECBOOT_VARS, VARS)
        os.chmod(VARS, 0o600)
        return run_installer(attempt_name("pukara-install" if serial else "pukara-noserial-install", number),
                             DISK, VARS, MEDIUM, handover,
                             after_install)

    try:
        with timed("install: installer"):
            try:
                status, printed, checks, disks = twice("install", attempt)
            except GuestError as error:
                fail(str(error))
    finally:
        # The response file and its disk hold both secrets.
        remove(work)
    lines = screen_lines(printed)
    with open(os.path.join(WORK, "install-transcript.txt" if serial else "install-noserial-transcript.txt"),
              "w") as handle:
        handle.write("\n".join(lines) + "\n")
    if status != 0:
        print_lines("the installer's last lines", lines[-40:])
        fail(f"the installer exited {status}; see {RUN_LOGS[-1]}")
    print_lines("installer: verification and other evidence", [l for l in lines if INSTALL_EVIDENCE.search(l)])
    say(f"disks the install ramdisk saw: {disks}")
    for command, code, output in checks:
        print_lines(f"in the ramdisk after the install: {command} (exit {code})", output.rstrip().split("\n"))
    kernels = sha256_listing_text(next(o for c, _, o in checks if c.startswith("sha256 /mnt/bsd")))
    want = {"/mnt/bsd": record["kernel_sha256"], "/mnt/bsd.base": record["base_kernel_sha256"],
            "/mnt/bsd.rd": record["ramdisk_sha256"]}
    if kernels != want:
        fail(f"the installed kernels are not the release's: {kernels}")
    loaders = {path.lower(): digest for path, digest in
               sha256_listing_text(next(o for c, _, o in checks if c.startswith("ls -lR /tmp/esp"))).items()}
    signed = [path for path in loaders if path.endswith("/bootx64.efi")]
    if not signed or any(loaders[path] != record["loader_sha256"] for path in signed):
        fail(f"the installed EFI system partition does not boot our signed loader: {loaders}")
    say(f"installed: /bsd, /bsd.base and /bsd.rd are the release's; {', '.join(signed)} "
        f"{'is' if len(signed) == 1 else 'are'} our signed loader")
    if not serial:
        # Decision GD: the installer wrote no boot.conf, and install.site
        # made an empty one.
        conf = next((code, output) for c, code, output in checks if c == "cat /mnt/etc/boot.conf")
        made = [line for line in lines if NO_SERIAL_MADE in line]
        if conf[0] != 0 or conf[1].strip() or not made:
            fail(f"--no-serial-console: /mnt/etc/boot.conf is not an empty file made by install.site "
                 f"(cat exit {conf[0]}: {conf[1].strip()!r}; install.site said "
                 f"{made[0].strip() if made else 'nothing about it'!r})")
        say(f"no serial console: the installer wrote no /etc/boot.conf; {made[0].strip()!r}; "
            f"cat /mnt/etc/boot.conf printed nothing")

    def boot(number):
        if not serial:
            return first_boot_single(attempt_name("pukara-noserial-firstboot", number), passphrase)
        return first_boot(attempt_name("pukara-firstboot", number), passphrase, password)

    with timed("install: first boot"):
        try:
            facts, to_passphrase, to_login = twice("first boot", boot)
        except GuestError as error:
            fail(str(error))
    say(f"first boot: passphrase prompt after {to_passphrase:.0f} s, "
        f"{'login prompt' if serial else 'single-user shell'} after {to_login:.0f} s")
    with open(os.path.join(WORK, "firstboot.txt" if serial else "firstboot-noserial.txt"), "w") as handle:
        for command, code, output in facts:
            handle.write(f"$ {command}    (exit {code})\n{output.rstrip()}\n")
            print_lines(f"first boot: {command} (exit {code})", output.rstrip().split("\n"))

    with timed("install: secrets search"):
        hygiene(named)

    write_record(IMAGE_TXT, [
        ("release_sha256_sig", record["release_sha256_sig"]),
        ("kernel_sha256", record["kernel_sha256"]),
        ("base_kernel_sha256", record["base_kernel_sha256"]),
        ("hostname", HOSTNAME),
        ("memory", MEMORY),
        ("smp", SMP),
        ("created", utc_now()),
    ] + ([] if serial else [("console", "display")]))
    say(f"image: {DISK}, {VARS}, {SECRETS_DIR}/, {IMAGE_TXT}")


def sha256_listing_text(text):
    hashes = {}
    for line in text.splitlines():
        match = re.fullmatch(r"SHA256 \((.+)\) = ([0-9a-f]{64})", line.strip())
        if match:
            hashes[match.group(1)] = match.group(2)
    return hashes


# ---- check-tamper ---------------------------------------------------------------

def after_refusal(vm, status):
    """Whether anything was unpacked onto the disk. The installer makes the
    new file systems and mounts them on /mnt before it looks at the sets,
    and leaves them mounted when it stops, so /mnt is the new disk."""
    mounted = capture(vm, "mount")
    empty = capture(vm, "ls -A /mnt; test ! -e /mnt/bsd && test ! -e /mnt/bin && "
                        "test ! -e /mnt/etc && test ! -e /mnt/usr/bin")
    return mounted, empty


def check_tamper(args):
    if not os.path.exists(RECORD):
        fail(f"{RECORD} is missing: run make-image.py medium")
    record = read_record(RECORD)
    site = record["site_set"]
    check_medium(TAMPERED, record["tampered_sha256"])
    work = os.path.join(WORK, "tamper")
    remove(work)
    password, passphrase = secrets.token_urlsafe(18), secrets.token_urlsafe(18)
    named = {"root password": password, "passphrase": passphrase}
    handover = handover_disk(work, password, passphrase)
    target = os.path.join(work, "target.qcow2")
    vars_path = os.path.join(work, "vars.fd")

    def attempt(number):
        remove(target, vars_path)
        guest.make_disk(target, DISK_SIZE)
        shutil.copyfile(SECBOOT_VARS, vars_path)
        return run_installer(attempt_name("pukara-tamper", number), target, vars_path, TAMPERED, handover,
                             after_refusal)

    try:
        with timed("check-tamper: installer"):
            try:
                status, printed, ((_, mounts), (empty, listing)), _ = twice("check-tamper", attempt)
            except GuestError as error:
                fail(str(error))
    finally:
        # Secrets, response file, throwaway disk and variable store.
        remove(work)

    lines = screen_lines(printed)
    refusal = f"Checksum test for {site} failed. PukaraBSD installs no unverified set."
    evidence = [l for l in lines if re.search(r"Verifying |Signature Verified|Installing |Checksum test|"
                                              r"unverified|CONGRATULATIONS|signify", l)]
    reasons = []
    if refusal.encode() not in printed:
        reasons.append(f"the installer did not print \"{refusal}\"")
    if status == 0:
        reasons.append("the installer exited 0")
    if b"CONGRATULATIONS" in printed or re.search(rb"Installing\s", printed):
        reasons.append("the installer installed something")
    if not re.search(r" on /mnt type ffs ", mounts):
        reasons.append("the new root file system is not mounted on /mnt, so the disk was not looked at")
    elif empty != 0:
        reasons.append("files from the sets are on the disk")
    print_lines("check-tamper: the installer's verification lines", evidence)
    print(f"    PKRINSTALL={status}=")
    print_lines("check-tamper: mount, after the installer stopped", mounts.rstrip().split("\n"))
    print_lines("check-tamper: ls -A /mnt, after the installer stopped", listing.rstrip().split("\n"))
    with timed("check-tamper: secrets search"):
        hygiene(named)
    if reasons:
        print(f"check-tamper: FAIL: {'; '.join(reasons)} (console log {RUN_LOGS[-1]})")
        return False
    print(f"check-tamper: PASS: byte {record['tamper_offset']} of {site} changed; the installer "
          f"reported the checksum failure for {site}, exited {status} and installed nothing "
          f"(console log {RUN_LOGS[-1]})")
    return True


# ---- check-upgrade (decision GY) -----------------------------------------------------

UPGRADE_REFUSAL = "PukaraBSD does not upgrade an installed system from this medium."


def check_upgrade(args):
    """Decision GY: the installer does not upgrade. On a new layer over the
    installed image, so that nothing this does reaches the image, the medium
    is booted and the encrypted disk opened in the installer's shell, as
    whoever wants an upgrade must do; then `upgrade` is run with a response
    file that answers every question it could ask. It must print the
    refusal, end with an error, unpack nothing and leave nothing mounted on
    /mnt. OpenBSD's installer, at that point, checks the file systems of the
    disk, mounts them and deletes parts of the system before it unpacks
    (docs/plans/README.md, "The installer's upgrade")."""
    for path in (DISK, VARS, os.path.join(SECRETS_DIR, "passphrase"), os.path.join(SECRETS_DIR, "root-password")):
        if not os.path.exists(path):
            fail(f"{path} is missing: run make-image.py install")
    if not os.path.exists(RECORD):
        fail(f"{RECORD} is missing: run make-image.py medium")
    check_medium(MEDIUM, read_record(RECORD)["medium_sha256"])
    with open(os.path.join(SECRETS_DIR, "passphrase"), encoding="utf-8") as handle:
        passphrase = handle.read().strip()
    with open(os.path.join(SECRETS_DIR, "root-password"), encoding="utf-8") as handle:
        password = handle.read().strip()
    work = os.path.join(WORK, "upgrade")
    remove(work)
    os.makedirs(work, mode=0o700)
    layer, vars_path = os.path.join(work, "layer.qcow2"), os.path.join(work, "vars.fd")

    def attempt(number):
        remove(layer, vars_path)
        subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", DISK, layer], check=True)
        shutil.copyfile(VARS, vars_path)
        vm = Guest(attempt_name("pukara-upgrade", number), [(layer, "qcow2", False), (MEDIUM, "raw", True)],
                   memory=INSTALL_MEMORY, smp=INSTALL_SMP, uefi_vars=vars_path, secure_boot=True, boot_disk=1)
        with running(vm):
            installer_shell(vm)
            vm.must("cd /dev && sh MAKEDEV sd0 sd1 sd2 sd3 && cd /", timeout=timeout(120))
            _, found = capture(vm, "for d in sd0 sd1; do disklabel $d 2>/dev/null | grep -q RAID && "
                                   "echo RAIDDISK=$d; done")
            match = re.search(r"RAIDDISK=(sd[01])", found)
            if not match:
                raise GuestError(f"{vm.name}: no disk with a RAID partition: the layer is not the installed image")
            disk = match.group(1)
            medium_disk = "sd1" if disk == "sd0" else "sd0"
            vm.sendline(f"bioctl -c C -l {disk}a softraid0; echo PKRSTATUS=$?=")
            vm.expect(r"Passphrase: ", timeout=timeout(120))
            send_secret(vm, passphrase + "\r")
            vm.expect(rb"PKRSTATUS=(\d+)=", timeout=timeout(180))
            unlocked = int(vm.child.match.group(1))
            vm.shell_prompt(timeout=timeout(60))
            _, volumes = capture(vm, "bioctl softraid0")
            volume = next((w for w in volumes.split() if re.fullmatch(r"sd\d", w) and w != disk), None)
            if unlocked != 0 or volume is None:
                raise GuestError(f"{vm.name}: the encrypted disk did not open (bioctl exit {unlocked}), "
                                 "so there is nothing an upgrade could be tried on")
            # The control: there is a system here that an installer could upgrade.
            _, label = capture(vm, f"cd /dev && sh MAKEDEV {volume}; cd /; disklabel {volume} | grep -c 4.2BSD")
            answers = [f"Which disk is the root disk = {volume}",
                       "Force checking of clean non-root filesystems = no",
                       "Location of sets = disk",
                       "Is the disk partition already mounted = no",
                       f"Which disk contains the install media = {medium_disk}",
                       f"Which {medium_disk} partition has the install sets = a",
                       f"Pathname to the sets = {REL}/{ARCH}",
                       f"INSTALL.{ARCH} not found. Use sets found here anyway = yes",
                       "Set name(s) = +site*"]
            vm.must("rm -f /tmp/u.conf; " + "; ".join(f"echo '{line}' >>/tmp/u.conf" for line in answers),
                    timeout=timeout(120))
            vm.sendline("upgrade -af /tmp/u.conf; echo PKRUPGRADE=$?=")
            vm.expect(rb"PKRUPGRADE=(\d+)=", timeout=timeout(1800))
            status = int(vm.child.match.group(1))
            printed = vm.child.before
            vm.shell_prompt(timeout=timeout(60))
            _, mounts = capture(vm, "mount")
            vm.sendline("reboot")
            vm.wait_exit(timeout(600))
        return status, printed, mounts, label.strip().split("\n")[-1].strip(), volume

    try:
        with timed("check-upgrade: installer"):
            try:
                status, printed, mounts, file_systems, volume = twice("check-upgrade", attempt)
            except GuestError as error:
                fail(str(error))
        with timed("check-upgrade: secrets search"):
            hygiene({"root password": password, "passphrase": passphrase})
    finally:
        remove(work)

    lines = screen_lines(printed)
    reasons = []
    if not (file_systems.isdigit() and int(file_systems) > 0):
        reasons.append(f"the control failed: no file system was found on {volume} for an upgrade to work on")
    if UPGRADE_REFUSAL.encode() not in printed:
        reasons.append(f"the installer did not print \"{UPGRADE_REFUSAL}\"")
    if status == 0:
        reasons.append("the installer exited 0")
    if re.search(rb"Installing\s|CONGRATULATIONS|upgrade the sets|Checking root filesystem|Mounting root", printed):
        reasons.append("the installer began an upgrade")
    if re.search(r" on /mnt", mounts):
        reasons.append("something is mounted under /mnt after the refusal")
    print_lines("check-upgrade: what the installer printed", [l for l in lines if l.strip()][-12:])
    print(f"    PKRUPGRADE={status}=")
    print_lines("check-upgrade: mount, after the installer stopped", mounts.rstrip().split("\n"))
    if reasons:
        print(f"check-upgrade: FAIL: {'; '.join(reasons)} (console log {RUN_LOGS[-1]})")
        return False
    print(f"check-upgrade: PASS: with the installed system's disk opened as {volume} ({file_systems} file "
          f"systems in its label), `upgrade` printed the refusal, exited {status}, and mounted and unpacked "
          f"nothing (console log {RUN_LOGS[-1]})")
    return True


# ---- main ---------------------------------------------------------------------------

def report_timings():
    print("timings:")
    for what, seconds in TIMINGS:
        print(f"  {seconds:7.0f} s  {what}")
    for incident in INCIDENTS:
        print(f"  note: {incident}")


def main():
    global SCALE
    parser = argparse.ArgumentParser(description="Make the PukaraBSD alpha disk image.")
    parser.add_argument("command", choices=("medium", "install", "check-tamper", "check-upgrade", "all"))
    parser.add_argument("--timeout-scale", type=float, default=1.0,
                        help="multiply every timeout by this (default 1)")
    parser.add_argument("--no-serial-console", action="store_true",
                        help="install only: answer no to the serial console, into pukara-noserial* "
                             "(see the top of this file)")
    args = parser.parse_args()
    if args.no_serial_console and args.command != "install":
        fail("--no-serial-console goes with install only")
    if not args.timeout_scale > 0:
        fail("--timeout-scale must be more than 0")
    SCALE = args.timeout_scale
    say(f"builder: {builder.BUILDER_DISK}; timeouts x{SCALE:g}")
    passed = True
    try:
        if args.command in ("medium", "all"):
            medium(args)
        if args.command in ("install", "all"):
            install(args)
        if args.command in ("check-tamper", "all"):
            passed = check_tamper(args)
        if args.command in ("check-upgrade", "all"):
            passed = check_upgrade(args) and passed
    finally:
        report_timings()
    sys.exit(0 if passed else 1)


if __name__ == "__main__":
    main()
