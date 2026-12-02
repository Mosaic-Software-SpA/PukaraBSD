#!/usr/bin/env python3
# Assemble the alpha release directory: the sets the installer installs, and
# one signature over all of them made with the TEST release key.
#
#   make-release.py --kernel BSD --base-kernel BSD --ramdisk BSD.RD --userland DIR
#
#   build/release/8.0/amd64/
#     bsd          the rebuilt kernel without prototype patches (kept as /bsd.base)
#     bsd.mp       the kernel the image runs (with --kernel from a prototype build)
#     bsd.rd       the install kernel whose installer trusts only our key
#     base80.tgz   OpenBSD's own, unchanged, checked against upstream/SHA256.lock
#     man80.tgz    the same
#     site80.tgz   everything PukaraBSD adds or replaces, made here
#     SHA256       the hashes of the six, in the installer's format
#     SHA256.sig   the same list, signed (decision AI: the signature names its
#                  key in its comment; signify has one algorithm)
#   build/release/efi/BOOTX64.EFI   the boot loader, signed for Secure Boot
#   build/release/report/           the gates' results and what was built from what
#
# The secret keys are read here, on the machine that signs, and never enter a
# guest. This script only reads archives; it runs nothing from them.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import gzip
import hashlib
import io
import os
import shutil
import struct
import subprocess
import sys
import tarfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILD = os.environ.get("PUKARA_BUILD", os.path.join(ROOT, "build"))
UPSTREAM = os.path.join(ROOT, "upstream")
KEYS = os.path.join(BUILD, "test-keys")
DL = os.path.join(BUILD, "upstream")
SITE_SRC = os.path.join(ROOT, "scripts", "alpha", "site")
PROTO = os.path.join(ROOT, "prototype")


def conf(path):
    values = {}
    with open(path) as handle:
        for line in handle:
            line = line.strip()
            if line and not line.startswith("#"):
                key, _, value = line.partition("=")
                values[key] = value
    return values


REL = conf(os.path.join(UPSTREAM, "release"))
RELEASE, SHORT, ARCH = REL["OPENBSD_RELEASE"], REL["OPENBSD_RELEASE_SHORT"], REL["OPENBSD_ARCH"]
ALPHA = conf(os.path.join(ROOT, "scripts", "alpha", "alpha.conf"))
EPOCH = int(ALPHA["PUKARA_SOURCE_DATE_EPOCH"])
OUT = os.path.join(BUILD, "release")
SETS = os.path.join(OUT, RELEASE, ARCH)
REPORT = os.path.join(OUT, "report")


def die(message):
    print(f"make-release.py: {message}", file=sys.stderr)
    sys.exit(1)


def note(message):
    print(f"make-release.py: {message}", file=sys.stderr)


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def locked(name):
    key = f"{RELEASE}/{ARCH}/{name}"
    with open(os.path.join(UPSTREAM, "SHA256.lock")) as handle:
        for line in handle:
            parts = line.split()
            if len(parts) == 2 and parts[1] == key:
                return parts[0]
    die(f"{key} is not in upstream/SHA256.lock: run fetch-release.sh sets")


def signify():
    return shutil.which("signify-openbsd") or shutil.which("signify") or die("signify is missing")


# ---- what an ELF file says about itself (gate S1) --------------------------

PT_LOAD, PT_GNU_STACK, PT_GNU_RELRO = 1, 0x6474E551, 0x6474E552
PF_X, PF_W = 1, 2
ET_EXEC, ET_DYN = 2, 3


def elf_facts(data):
    """Returns None for anything that is not a 64-bit little-endian ELF file,
    else (type, [problems])."""
    if len(data) < 64 or data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        return None
    e_type = struct.unpack_from("<H", data, 16)[0]
    e_phoff = struct.unpack_from("<Q", data, 32)[0]
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54)
    problems = []
    relro = False
    for index in range(e_phnum):
        offset = e_phoff + index * e_phentsize
        if offset + 56 > len(data):
            problems.append("program headers run past the end of the file")
            break
        p_type, p_flags = struct.unpack_from("<II", data, offset)
        if p_type == PT_LOAD and p_flags & PF_W and p_flags & PF_X:
            problems.append("a segment is writable and executable")
        if p_type == PT_GNU_STACK and p_flags & PF_X:
            problems.append("asks for an executable stack")
        if p_type == PT_GNU_RELRO:
            relro = True
    if e_type == ET_EXEC:
        problems.append("not position-independent")
    if e_type == ET_DYN and e_phnum and not relro:
        problems.append("no read-only-after-relocation segment")
    return e_type, problems


# ---- reading OpenBSD's sets -------------------------------------------------

def scan_set(path, want_files):
    """One pass over a set. Returns (hash lines for the verification list,
    set-ID inventory, ELF findings, the wanted files' contents)."""
    listed, setid, elf, wanted = {}, [], [], {}
    with tarfile.open(path, "r:gz") as tar:
        for info in tar:
            if not info.isfile():
                continue
            name = "/" + info.name.lstrip("./")
            base = os.path.basename(name)
            executable = info.mode & 0o111
            library = ".so" in base
            if info.mode & 0o6000:
                setid.append((name, info.mode & 0o7777, info.uname or str(info.uid), info.gname or str(info.gid)))
            if not (executable or library or name in want_files):
                continue
            data = tar.extractfile(info).read()
            if name in want_files:
                wanted[name] = data
            if executable or library:
                listed[name] = hashlib.sha256(data).hexdigest()
                facts = elf_facts(data)
                if facts is not None:
                    elf.append((name, facts[0], facts[1]))
    return listed, setid, elf, wanted


# ---- the site set ------------------------------------------------------------

class Site:
    def __init__(self):
        self.files = {}

    def add(self, name, data, mode=0o644):
        if isinstance(data, str):
            data = data.encode()
        assert name.startswith("/") and name not in self.files, name
        self.files[name] = (data, mode)

    def add_tree(self, source, target, mode=None):
        for directory, subdirs, names in os.walk(source):
            subdirs.sort()
            for entry in sorted(names):
                path = os.path.join(directory, entry)
                relative = os.path.relpath(path, source)
                with open(path, "rb") as handle:
                    data = handle.read()
                file_mode = mode if mode is not None else (0o755 if os.stat(path).st_mode & 0o100 else 0o644)
                self.add(os.path.join(target, relative), data, file_mode)

    def write(self, path, new_directories):
        """A set whose bytes depend only on its content: fixed owner, fixed
        time, sorted names, no time in the gzip header."""
        raw = io.BytesIO()
        with tarfile.open(fileobj=raw, mode="w", format=tarfile.USTAR_FORMAT) as tar:
            for directory in sorted(new_directories):
                info = tarfile.TarInfo("." + directory)
                info.type = tarfile.DIRTYPE
                info.mode = 0o755
                info.mtime = EPOCH
                tar.addfile(info)
            for name in sorted(self.files):
                data, mode = self.files[name]
                info = tarfile.TarInfo("." + name)
                info.size = len(data)
                info.mode = mode
                info.mtime = EPOCH
                tar.addfile(info, io.BytesIO(data))
        with open(path, "wb") as handle:
            with gzip.GzipFile(fileobj=handle, mode="wb", compresslevel=9, mtime=0, filename="") as packed:
                packed.write(raw.getvalue())


def noop_relink_kit():
    """What takes the place of /usr/share/relink/kernel.tgz: the same layout
    the installer and /usr/libexec/reorder_kernel expect, doing nothing."""
    makefile = (
        "# PukaraBSD alpha: this kernel is not relinked at install or at boot.\n"
        "# Decision U wants a relinked kernel signed with a key held by the\n"
        "# machine's TPM; that needs a TPM driver that does not exist yet, and an\n"
        "# unsigned relinked kernel would not be the one the release signed.\n"
        "newbsd reconfig newinstall:\n"
        "\t@true\n"
    ).encode()
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for config in ("GENERIC", "GENERIC.MP"):
            info = tarfile.TarInfo(config)
            info.type = tarfile.DIRTYPE
            info.mode = 0o700
            info.mtime = EPOCH
            tar.addfile(info)
            info = tarfile.TarInfo(config + "/Makefile")
            info.size = len(makefile)
            info.mode = 0o600
            info.mtime = EPOCH
            tar.addfile(info, io.BytesIO(makefile))
    out = io.BytesIO()
    with gzip.GzipFile(fileobj=out, mode="wb", compresslevel=9, mtime=0, filename="") as packed:
        packed.write(raw.getvalue())
    return out.getvalue()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--kernel", required=True, help="the kernel the image runs")
    parser.add_argument("--base-kernel", required=True, help="the rebuilt kernel without prototype patches")
    parser.add_argument("--ramdisk", required=True, help="bsd.rd made by make-ramdisk.sh")
    parser.add_argument("--userland", required=True, help="output directory of build-userland.sh")
    parser.add_argument("--vexec-mode", default="enforce", choices=("off", "report", "enforce"))
    args = parser.parse_args()

    release_sec = os.path.join(KEYS, "pukara-test-release.sec")
    release_pub = os.path.join(KEYS, "pukara-test-release.pub")
    for path in (release_sec, release_pub, os.path.join(KEYS, "db.key")):
        if not os.path.exists(path):
            die(f"{path} is missing: run make-test-keys.sh")
    for path in (args.kernel, args.base_kernel, args.ramdisk):
        if not os.path.isfile(path):
            die(f"{path} is missing")

    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(SETS)
    os.makedirs(REPORT)
    os.makedirs(os.path.join(OUT, "efi"))

    # ---- OpenBSD's sets: unchanged, and the same bytes the lock names ------
    upstream_sets = [f"base{SHORT}.tgz", f"man{SHORT}.tgz"]
    listed, setid, elf = {}, [], []
    wanted = {}
    for name in upstream_sets:
        source = os.path.join(DL, name)
        if sha256_file(source) != locked(name):
            die(f"{source} is not the file upstream/SHA256.lock names")
        note(f"reading {name}")
        part_listed, part_setid, part_elf, part_wanted = scan_set(
            source, {"/usr/mdec/BOOTX64.EFI", "/etc/mail/smtpd.conf"})
        listed.update(part_listed)
        setid += part_setid
        elf += part_elf
        wanted.update(part_wanted)
        shutil.copyfile(source, os.path.join(SETS, name))

    # ---- the boot loader, signed for Secure Boot ----------------------------
    loader = wanted.get("/usr/mdec/BOOTX64.EFI") or die("no /usr/mdec/BOOTX64.EFI in the base set")
    unsigned = os.path.join(OUT, "efi", "BOOTX64.unsigned.EFI")
    signed = os.path.join(OUT, "efi", "BOOTX64.EFI")
    with open(unsigned, "wb") as handle:
        handle.write(loader)
    result = subprocess.run(
        ["sbsign", "--key", os.path.join(KEYS, "db.key"), "--cert", os.path.join(KEYS, "db.crt"),
         "--output", signed, unsigned], capture_output=True, text=True)
    if result.returncode != 0 or not os.path.exists(signed):
        die(f"sbsign failed: {result.stderr}")
    with open(os.path.join(REPORT, "sbsign.txt"), "w") as handle:
        handle.write(result.stdout + result.stderr)
    check = subprocess.run(["sbverify", "--cert", os.path.join(KEYS, "db.crt"), signed],
                           capture_output=True, text=True)
    if check.returncode != 0:
        die(f"the signed loader does not verify: {check.stderr}")

    # ---- the site set ---------------------------------------------------------
    site = Site()
    site.add_tree(SITE_SRC, "/")
    with open(release_pub, "rb") as handle:
        site.add("/etc/signify/pukara-test-release.pub", handle.read())
    with open(signed, "rb") as handle:
        site.add("/usr/mdec/BOOTX64.EFI", handle.read(), 0o444)
    site.add("/usr/share/relink/kernel.tgz", noop_relink_kit(), 0o600)

    # Local mail still works; nothing listens for it on a network address.
    smtpd = wanted.get("/etc/mail/smtpd.conf")
    if smtpd is None:
        die("no /etc/mail/smtpd.conf in the base set")
    lines = smtpd.decode().splitlines()
    if "listen on lo0" not in lines:
        die("smtpd.conf of the release has no 'listen on lo0' line: look at it again")
    lines[lines.index("listen on lo0")] = (
        "# PukaraBSD: no listener on the loopback address (decision AG and the\n"
        "# alpha's \"nothing listens\"); local mail goes through the socket above.")
    site.add("/etc/mail/smtpd.conf", "\n".join(lines) + "\n")

    bin_dir = os.path.join(args.userland, "bin")
    programs = sorted(os.listdir(bin_dir)) if os.path.isdir(bin_dir) else []
    if "pukara-kctl" not in programs:
        die(f"{bin_dir}/pukara-kctl is missing: run build-userland.sh")
    for program in programs:
        with open(os.path.join(bin_dir, program), "rb") as handle:
            site.add(f"/usr/pukara/bin/{program}", handle.read(), 0o555)

    # The prototypes' own tests, to run on the booted image.
    tests = "/usr/pukara/share/tests"
    for script in ("cells-test.sh", "vexec-test.sh"):
        with open(os.path.join(PROTO, "kernel-tools", script), "rb") as handle:
            site.add(f"{tests}/{script}", handle.read(), 0o555)
    for crate in sorted(os.listdir(PROTO)):
        smoke = os.path.join(PROTO, crate, "smoke.sh")
        if not os.path.isfile(smoke):
            continue
        with open(smoke, "rb") as handle:
            site.add(f"{tests}/{crate}/smoke.sh", handle.read(), 0o555)
        workers = os.path.join(PROTO, crate, "workers")
        if os.path.isdir(workers):
            site.add_tree(workers, f"{tests}/{crate}/workers", 0o555)

    kernel_hash = sha256_file(args.kernel)
    base_kernel_hash = sha256_file(args.base_kernel)
    head = subprocess.run(["git", "-C", ROOT, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    dirty = subprocess.run(["git", "-C", ROOT, "status", "--porcelain", "--untracked-files=no"],
                           capture_output=True, text=True).stdout.strip()
    site.add("/etc/pukara/release", "".join(f"{k}={v}\n" for k, v in (
        ("name", "PukaraBSD"),
        ("version", "0.0-alpha"),
        ("status", "alpha prototype, signed with TEST keys, not for use"),
        ("openbsd_release", RELEASE),
        ("arch", ARCH),
        ("source_commit", head + ("+uncommitted-changes" if dirty else "")),
        ("source_date_epoch", EPOCH),
        ("kernel_sha256", kernel_hash),
        ("base_kernel_sha256", base_kernel_hash),
    )))
    site.add("/etc/pukara/vexec.mode", args.vexec_mode + "\n")

    # Gate S2: the inventory of set-user-ID and set-group-ID files. The site
    # set adds none, and the boot test compares the installed system with it.
    for name, (data, mode) in site.files.items():
        if mode & 0o6000:
            die(f"the site set would add a set-ID file: {name}")
    setid.sort()
    inventory = "".join(f"{mode:04o} {user}:{group} {name}\n" for name, mode, user, group in setid)
    site.add("/etc/pukara/setuid.list", inventory)

    # The list for load-time verification: every file of the sets that can
    # be executed or loaded as a library, by content. It is signed with the
    # release key, and rc.securelevel checks that before it hands the hashes
    # to the kernel.
    for name, (data, mode) in site.files.items():
        if mode & 0o111 or ".so" in os.path.basename(name):
            listed[name] = hashlib.sha256(data).hexdigest()
            facts = elf_facts(data)
            if facts is not None:
                elf.append((name, facts[0], facts[1]))
    manifest = "".join(f"SHA256 ({name}) = {listed[name]}\n" for name in sorted(listed))
    manifest_path = os.path.join(REPORT, "vexec.manifest")
    with open(manifest_path, "w") as handle:
        handle.write(manifest)
    subprocess.run([signify(), "-S", "-s", release_sec, "-m", manifest_path,
                    "-x", manifest_path + ".sig"], check=True)
    site.add("/etc/pukara/vexec.manifest", manifest)
    with open(manifest_path + ".sig", "rb") as handle:
        site.add("/etc/pukara/vexec.manifest.sig", handle.read())

    new_directories = set()
    for name in site.files:
        for prefix in ("/etc/pukara", "/usr/pukara"):
            directory = os.path.dirname(name)
            while directory.startswith(prefix):
                new_directories.add(directory)
                directory = os.path.dirname(directory)
    site_name = f"site{SHORT}.tgz"
    site.write(os.path.join(SETS, site_name), new_directories)

    # ---- kernels --------------------------------------------------------------
    # The installer puts bsd.mp in place as /bsd on a machine with more than
    # one processor and keeps bsd as /bsd.sp; install.site renames that to
    # /bsd.base, the kernel to fall back to.
    shutil.copyfile(args.base_kernel, os.path.join(SETS, "bsd"))
    shutil.copyfile(args.kernel, os.path.join(SETS, "bsd.mp"))
    shutil.copyfile(args.ramdisk, os.path.join(SETS, "bsd.rd"))

    # ---- one signed list over everything --------------------------------------
    names = sorted(os.listdir(SETS))
    with open(os.path.join(SETS, "SHA256"), "w") as handle:
        for name in names:
            handle.write(f"SHA256 ({name}) = {sha256_file(os.path.join(SETS, name))}\n")
    subprocess.run([signify(), "-S", "-e", "-s", release_sec, "-m", os.path.join(SETS, "SHA256"),
                    "-x", os.path.join(SETS, "SHA256.sig")], check=True)
    subprocess.run([signify(), "-V", "-q", "-e", "-p", release_pub, "-x", os.path.join(SETS, "SHA256.sig"),
                    "-m", "/dev/null"], check=True)

    # ---- the gates' results ----------------------------------------------------
    with open(os.path.join(REPORT, "setuid.list"), "w") as handle:
        handle.write(inventory)
    bad = [(name, problems) for name, kind, problems in elf if problems]
    with open(os.path.join(REPORT, "mitigations.txt"), "w") as handle:
        handle.write(f"ELF files examined: {len(elf)}\n")
        handle.write(f"position-independent or shared: {sum(1 for _, kind, _ in elf if kind == ET_DYN)}\n")
        handle.write(f"files with findings: {len(bad)}\n")
        for name, problems in sorted(bad):
            handle.write(f"{name}: {'; '.join(problems)}\n")
    with open(os.path.join(REPORT, "summary.txt"), "w") as handle:
        handle.write(f"sets: {' '.join(names)}\n")
        handle.write(f"verification list: {len(listed)} files\n")
        handle.write(f"set-ID files in the sets: {len(setid)}\n")
        handle.write(f"ELF files examined: {len(elf)}; with findings: {len(bad)}\n")
        handle.write(f"kernel (bsd.mp): {kernel_hash}\n")
        handle.write(f"base kernel (bsd): {base_kernel_hash}\n")
        handle.write(f"site set: {sha256_file(os.path.join(SETS, site_name))}\n")
    with open(os.path.join(REPORT, "summary.txt")) as handle:
        sys.stderr.write(handle.read())
    note(f"ok: {SETS}")


if __name__ == "__main__":
    main()
