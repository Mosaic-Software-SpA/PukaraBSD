#!/usr/bin/env python3
# Assemble the alpha release directory: the sets the installer installs, and
# one signature over all of them made with the TEST release key.
#
#   make-release.py --kernel BSD --base-kernel BSD --ramdisk BSD.RD --userland DIR
#                   [--source-commit COMMIT] [--vexec-mode off|report|enforce]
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
# The output depends only on the inputs: the files named on the command line,
# the keys, OpenBSD's sets, the files under scripts/alpha/site and prototype,
# and alpha.conf. Not on the clock, the user, the umask, the locale, the
# working directory, the zlib version, or the state of the Git tree (the
# commit is recorded only if it is given with --source-commit; what Git says
# goes to report/provenance.txt, which is not part of any set).
#
# The site set is a tar file that the installer unpacks as root with
# "tar -zxphf - -C /mnt" (install_files in distrib/miniroot/install.sub), after
# base, so that it can replace files. That keeps modes and owners from the
# headers, and it applies the header of every directory entry to the directory,
# which already exists on the system. So the set holds a directory entry only
# for a directory that base and man do not create, and a file only at a path
# on the lists below. tar looks the owner up by name first, in the installer's
# own passwd and group files, and takes the number from the header if the
# name is unknown: the headers carry both, and they agree.
#
# The secret keys are read here, on the machine that signs, and never enter a
# guest. This script only reads archives; it runs nothing from them (it does
# run sbsign, signify, and a C compiler for a four-line time shim).
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import difflib
import hashlib
import io
import os
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import zlib
from collections import Counter, namedtuple

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILD = os.environ.get("PUKARA_BUILD", os.path.join(ROOT, "build"))
UPSTREAM = os.path.join(ROOT, "upstream")
KEYS = os.path.join(BUILD, "test-keys")
DL = os.path.join(BUILD, "upstream")
SITE_SRC = os.path.join(ROOT, "scripts", "alpha", "site")
PROTO = os.path.join(ROOT, "prototype")
CELL_MODEL = os.path.join(ROOT, "docs", "specs", "cell-model")
REPLAY_GATE = os.path.join(CELL_MODEL, "replay", "gate")


def conf(path):
    values = {}
    with open(path, encoding="utf-8") as handle:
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

# The only files the site set may put where base already has one. The mode and
# owner of each is taken from base, so that only the content changes.
REPLACES = (
    "/etc/mail/smtpd.conf",
    "/etc/motd",
    "/etc/rc",
    "/etc/syslog.conf",
    "/usr/mdec/BOOTX64.EFI",
    "/usr/share/relink/kernel.tgz",
)

# OpenBSD's /etc/rc, changed in two places (each anchor must appear exactly
# once, or the script stops): right after the local file systems are mounted
# read-write, the list for load-time verification goes to the kernel
# (/etc/pukara/rc.vexec) and the boot stops in single-user mode if it cannot;
# then savecore and acpidump, which read kernel memory and so need
# securelevel 0, run there instead of later, and the securelevel rises to 1.
RC_MOUNTED = "\nmount -uw /\n"
RC_EARLY = """\
# PukaraBSD: load-time verification starts here, before anything else runs,
# and the boot goes no further if it cannot (see /etc/pukara/rc.vexec).
if ! sh /etc/pukara/rc.vexec; then
	echo 'pukara: LOAD-TIME VERIFICATION IS NOT IN FORCE. The boot stops here,'
	echo 'pukara: in single-user mode: no network, no daemons. Repair, then reboot.'
	exit 1
fi
# PukaraBSD: savecore(8) and acpidump(8) read kernel memory, which only
# securelevel 0 allows: they run here, under verification. Then the
# securelevel rises to 1, so that nothing the configuration files below can
# start is able to clear an immutable flag. rc.securelevel raises it to 2.
if [[ -d /var/crash ]]; then
	savecore $savecore_flags /var/crash
fi
if [[ -x /usr/sbin/acpidump ]]; then
	acpidump -q -o /var/db/acpi/
fi
# PukaraBSD, decision GP: the record of refusals is rotated here, where its
# append-only flag can still be cleared and syslogd does not run yet. Over
# 1 MiB, /var/log/kernel becomes /var/log/kernel.N (N one more than the
# highest there), immutable, and a new empty file with the same owner, mode
# and flag takes its place. Nothing is deleted. A failure is printed; the
# boot goes on.
(
	f=/var/log/kernel
	if [[ -f $f && ! -h $f ]] && (($(stat -f %z $f) > 1048576)); then
		n=0
		for old in $f.*; do
			old=${old#$f.}
			[[ $old == +([0-9]) ]] && ((10#$old > n)) && n=$((10#$old))
		done
		n=$((n + 1))
		owner=$(stat -f %u $f) group=$(stat -f %g $f) mode=$(stat -f %Mp%Lp $f)
		if ! chflags nosappnd $f; then
			echo "could not clear the flag of $f: it is not rotated"
		elif ! mv $f $f.$n; then
			echo "could not move $f to $f.$n: it is not rotated"
			chflags sappnd $f || echo "could not set sappnd on $f again"
		else
			chflags schg $f.$n || echo "could not make $f.$n immutable"
			install -m $mode -o $owner -g $group /dev/null $f &&
			    chflags sappnd $f || echo "could not make a new append-only $f"
			echo "$f moved to $f.$n, immutable; a new $f"
		fi
	fi
) 2>&1 | sed 's/^/pukara: /'
sysctl kern.securelevel=1 >/dev/null
if (($(sysctl -n kern.securelevel) < 1)); then
	echo 'pukara: the securelevel did not rise to 1. The boot stops here.'
	exit 1
fi
"""
RC_LATE = """\
# /var/crash should be a directory or a symbolic link to the crash directory
# if core dumps are to be saved.
if [[ -d /var/crash ]]; then
	savecore $savecore_flags /var/crash
fi

# Store ACPI tables in /var/db/acpi to be used by sendbug(1).
if [[ -x /usr/sbin/acpidump ]]; then
	acpidump -q -o /var/db/acpi/
fi
"""
RC_LATE_NOW = "# PukaraBSD: savecore and acpidump ran earlier, before the securelevel rose.\n"
# Decision CP: /bsd is immutable (rc.securelevel), with mode 600 from
# install.site. /etc/rc runs "chmod og-rwx /bsd" at every boot, which fails
# on an immutable file even when it changes nothing, and prints an error.
# It now runs only when the mode is not 600, where its failure is worth
# seeing.
RC_CHMOD = "\nchmod og-rwx /bsd\n"
RC_CHMOD_NOW = """
# PukaraBSD: /bsd is immutable, with mode 600 from install.site.
[[ $(stat -f %Lp /bsd) == 600 ]] || chmod og-rwx /bsd
"""
# /etc/rc rewrites the first line of /etc/motd at every boot. /etc/motd is
# the release's file, checked by content and immutable (decision CV), so
# that step goes.
RC_MOTD = """\
# Patch /etc/motd.
if [[ ! -f /etc/motd ]]; then
	install -c -o root -g wheel -m 664 /dev/null /etc/motd
fi
if T=$(mktemp /tmp/_motd.XXXXXXXXXX); then
	sysctl -n kern.version | sed 1q >$T
	sed -n '/^$/,$p' </etc/motd >>$T
	cmp -s $T /etc/motd || cp $T /etc/motd
	rm -f $T
fi
"""
RC_MOTD_NOW = "# PukaraBSD: /etc/motd is the release's file and is not rewritten at boot.\n"
# Decision CO: every kernel message also goes to an append-only file.
SYSLOG_LINE = "kern.debug\t\t\t\t\t\t/var/log/kernel\n"
# Where the site set may put anything else (it must not exist in base).
SITE_ROOTS = ("/etc/", "/usr/pukara/")
SITE_FILES = ("/install.site",)
# The installer's extraction of base unpacks this archive too (install mode).
NESTED = "/var/sysmerge/etc.tgz"
# pukara-kctl vexec_add refuses a longer list.
MAX_HASHES = 65536
# Boot code: has execute bits, is not run by the system.
BOOT_CODE = "/usr/mdec/"
# How much of each file is kept to read its ELF headers.
HEAD = 1 << 16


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


def write_text(path, text):
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


def locked(name):
    key = f"{RELEASE}/{ARCH}/{name}"
    with open(os.path.join(UPSTREAM, "SHA256.lock"), encoding="utf-8") as handle:
        for line in handle:
            parts = line.split()
            if len(parts) == 2 and parts[1] == key:
                return parts[0]
    die(f"{key} is not in upstream/SHA256.lock: run fetch-release.sh sets")


def signify():
    return shutil.which("signify-openbsd") or shutil.which("signify") or die("signify is missing")


def check_path(path):
    """A path that can sit in a manifest line, in the set-ID inventory and in
    a tar header: absolute, clean, printable, valid UTF-8 (a newline would end
    the line, and pukara-kctl refuses the whole list at a line it cannot read)."""
    parts = path.split("/")
    if (not path.startswith("/") or "" in parts[1:] and path != "/" or "." in parts or ".." in parts
            or any(ord(c) < 0x20 or ord(c) == 0x7F for c in path)):
        die(f"not a path I will put in a list: {path!r}")
    try:
        path.encode("utf-8")
    except UnicodeEncodeError:
        die(f"not valid UTF-8: {path!r}")


def ancestors(path):
    """"/a/b/c" gives "/a/b", "/a"."""
    parent = os.path.dirname(path)
    while parent not in ("", "/"):
        yield parent
        parent = os.path.dirname(parent)


# ---- what an ELF file says about itself (gate S1) --------------------------

PT_LOAD, PT_GNU_STACK, PT_GNU_RELRO = 1, 0x6474E551, 0x6474E552
PT_OPENBSD_WXNEEDED = 0x65A3DBE7
PF_X, PF_W = 1, 2
ET_REL, ET_EXEC, ET_DYN = 1, 2, 3


def elf_info(head):
    """None if the start of a file is not an ELF header. Else (examined,
    type, problems). Only 64-bit little-endian files are examined; any other
    ELF file is named (examined is False), not judged."""
    if len(head) < 20 or head[:4] != b"\x7fELF":
        return None
    order = ">" if head[5] == 2 else "<"
    e_type = struct.unpack_from(order + "H", head, 16)[0]
    if len(head) < 64 or head[4] != 2 or head[5] != 1:
        return False, e_type, []
    e_phoff = struct.unpack_from("<Q", head, 32)[0]
    e_phentsize, e_phnum = struct.unpack_from("<HH", head, 54)
    problems = []
    relro = False
    for index in range(e_phnum):
        offset = e_phoff + index * e_phentsize
        if e_phentsize < 56 or offset + 56 > len(head):
            return False, e_type, []
        p_type, p_flags = struct.unpack_from("<II", head, offset)
        if p_type == PT_LOAD and p_flags & PF_W and p_flags & PF_X:
            problems.append("a segment is writable and executable")
        if p_type == PT_GNU_STACK and p_flags & PF_X:
            problems.append("asks for an executable stack")
        if p_type == PT_OPENBSD_WXNEEDED:
            problems.append("asks to run where writable and executable memory is allowed (wxallowed)")
        if p_type == PT_GNU_RELRO:
            relro = True
    if e_type == ET_EXEC:
        problems.append("not position-independent")
    if e_type == ET_DYN and e_phnum and not relro:
        problems.append("no read-only-after-relocation segment")
    return True, e_type, problems


def file_kind(head):
    """What the start of a file says it is: elf, script, or other."""
    if head[:4] == b"\x7fELF":
        return "elf"
    if head[:2] == b"#!":
        return "script"
    return "other"


def runs_as_code(mode, elf):
    """Whether the system can execute the file, or map it as code (a program
    or a shared library): it has an execute bit, or it is an ELF program or
    shared object, whatever its name and mode. Object files (ET_REL) and
    archives are only linked, never run."""
    return bool(mode & 0o111) or (elf is not None and elf[1] in (ET_EXEC, ET_DYN))


# ---- reading OpenBSD's sets -------------------------------------------------

Entry = namedtuple("Entry", "mode uname gname uid gid digest kind elf")


class Scan:
    """What the installer will find after it unpacks sets: files with their
    modes and owners, directories, symbolic links."""

    def __init__(self):
        self.files, self.dirs, self.symlinks, self.wanted = {}, set(), set(), {}
        self.links = {}   # symbolic link -> its target, as the archive has it
        self.dirmodes = {}   # directory -> "UID:GID:MODE" (four octal digits), as the archive has it

    def merge(self, other):
        self.files.update(other.files)
        self.dirs |= other.dirs
        self.symlinks |= other.symlinks
        self.links.update(other.links)
        for name, spec in other.dirmodes.items():
            if self.dirmodes.setdefault(name, spec) != spec:
                die(f"{name}: two archives give the directory different owners or modes")
        self.wanted.update(other.wanted)

    def all_dirs(self):
        known = set(self.dirs)
        for path in list(self.files) + list(self.symlinks) + list(self.dirs):
            known.update(ancestors(path))
        return known


def member_path(name, label):
    if name in (".", "./"):
        return "/"
    rest = name[2:] if name.startswith("./") else name
    path = "/" + rest.rstrip("/")
    if name.startswith("/") or "\\" in name:
        die(f"{label}: {name!r} is not under ./")
    check_path(path)
    return path


def read_member(tar, info, keep):
    handle = tar.extractfile(info)
    digest = hashlib.sha256()
    head = handle.read(HEAD)
    digest.update(head)
    parts = [head]
    while True:
        block = handle.read(1 << 20)
        if not block:
            break
        digest.update(block)
        if keep:
            parts.append(block)
    return digest.hexdigest(), head, (b"".join(parts) if keep else None)


def scan_archive(tar, label, scan, want):
    for info in tar:
        name = member_path(info.name, label)
        if info.isdir():
            scan.dirs.add(name)
            spec = f"{info.uid}:{info.gid}:{info.mode & 0o7777:04o}"
            if scan.dirmodes.setdefault(name, spec) != spec:
                die(f"{label}: the directory {name} comes twice, with different owners or modes")
            continue
        if info.issym():
            scan.symlinks.add(name)
            scan.links[name] = info.linkname
            continue
        owner = (info.mode & 0o7777, info.uname or "", info.gname or "", info.uid, info.gid)
        if info.isreg():
            keep = name in want or name == NESTED
            digest, head, data = read_member(tar, info, keep)
            kind, elf = file_kind(head), elf_info(head)
            if name == NESTED:
                with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as inner:
                    scan_archive(inner, label + "!" + os.path.basename(NESTED), scan, want)
            elif name in want:
                scan.wanted[name] = data
        elif info.islnk():
            # A hard link names a file that came earlier in the same archive.
            # tarfile does not call it a regular file, which is how the
            # first version of this script missed 282 files.
            target = member_path(info.linkname, label)
            if target not in scan.files:
                die(f"{label}: {name} is a link to {target}, which is not in the archive before it")
            digest, kind, elf = scan.files[target].digest, scan.files[target].kind, scan.files[target].elf
            if name in want:
                die(f"{label}: {name} is a hard link: cannot be used as a template")
        else:
            die(f"{label}: {name} is neither a file, a directory nor a link (type {info.type!r})")
        scan.files[name] = Entry(*owner, digest, kind, elf)


def scan_set(path, want):
    scan = Scan()
    with tarfile.open(path, "r:gz", encoding="utf-8", errors="strict") as tar:
        scan_archive(tar, os.path.basename(path), scan, want)
    return scan


# ---- the site set ------------------------------------------------------------

SiteFile = namedtuple("SiteFile", "data mode uname gname uid gid")
BIN_GID = 7  # group bin, as in /etc/group of OpenBSD


def owner_for(name):
    """Files under /usr are root:bin in OpenBSD, those under /etc root:wheel."""
    return ("root", "bin", 0, BIN_GID) if name.startswith("/usr/") else ("root", "wheel", 0, 0)


def deflate_stored(data):
    """The data as deflate "stored" blocks. zlib's choice of block sizes and
    its compressed output change between versions; this does not."""
    out = bytearray()
    pos = 0
    while True:
        chunk = data[pos:pos + 65535]
        pos += len(chunk)
        final = pos >= len(data)
        out += struct.pack("<BHH", 1 if final else 0, len(chunk), len(chunk) ^ 0xFFFF) + chunk
        if final:
            return bytes(out)


def gzip_bytes(data):
    """A gzip file that depends on the data and on nothing else: no name, no
    time, stored blocks. Any gunzip reads it. The sets are small enough that
    compressing them is not worth a hidden input (the zlib version)."""
    header = b"\x1f\x8b\x08\x00" + b"\x00\x00\x00\x00" + b"\x00\xff"  # no flags, time 0, OS unknown
    return header + deflate_stored(data) + struct.pack("<II", zlib.crc32(data) & 0xFFFFFFFF, len(data) & 0xFFFFFFFF)


def tar_bytes(members):
    """An ustar archive. members: (name, is_dir, data, mode, uname, gname, uid, gid)
    in the order given."""
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.USTAR_FORMAT, encoding="utf-8") as tar:
        for name, is_dir, data, mode, uname, gname, uid, gid in members:
            info = tarfile.TarInfo(name)
            info.mode, info.mtime = mode, EPOCH
            info.uname, info.gname, info.uid, info.gid = uname, gname, uid, gid
            if is_dir:
                info.type = tarfile.DIRTYPE
                tar.addfile(info)
            else:
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
    return raw.getvalue()


class Site:
    def __init__(self):
        self.files = {}

    def add(self, name, data, mode=0o644):
        if isinstance(data, str):
            data = data.encode("utf-8")
        check_path(name)
        if name in self.files:
            die(f"the site set would hold {name} twice")
        if mode & 0o6000:
            die(f"the site set would add a set-ID file: {name}")
        self.files[name] = SiteFile(data, mode, *owner_for(name))

    def add_tree(self, source, target, mode=None):
        for directory, subdirs, names in os.walk(source):
            subdirs.sort()
            for entry in sorted(names):
                path = os.path.join(directory, entry)
                if os.path.islink(path) or not os.path.isfile(path):
                    die(f"{path} is not a plain file")
                relative = os.path.relpath(path, source).replace(os.sep, "/")
                with open(path, "rb") as handle:
                    data = handle.read()
                file_mode = mode if mode is not None else (0o755 if os.stat(path).st_mode & 0o100 else 0o644)
                self.add(os.path.join(target, relative), data, file_mode)
            for entry in subdirs:
                if os.path.islink(os.path.join(directory, entry)):
                    die(f"{os.path.join(directory, entry)} is a symbolic link")

    def check_against(self, base):
        """Only paths that are meant to be there, and nothing that would
        change a file, a directory or a link of base or man by accident."""
        for name in self.files:
            if not (name in SITE_FILES or name.startswith(SITE_ROOTS) or name in REPLACES):
                die(f"the site set would put a file outside its paths: {name}")
            if name in base.files and name not in REPLACES:
                die(f"the site set would replace {name} of base or man: not on the list (REPLACES)")
            if name in base.dirs or name in base.symlinks:
                die(f"the site set would put a file where base has a directory or a link: {name}")
            for parent in ancestors(name):
                if parent in base.symlinks or parent in base.files:
                    die(f"{name} lies below {parent}, a link or file of base")
        for name in REPLACES:
            if name not in base.files:
                die(f"{name} is not in base or man: nothing to take the mode and owner from")
            if base.files[name].mode & 0o6000:
                die(f"{name} is a set-ID file in base")

    def inherit(self, base):
        """The mode and owner of a replaced file are those of the file it replaces."""
        for name in REPLACES:
            if name in self.files:
                old = base.files[name]
                self.files[name] = self.files[name]._replace(
                    mode=old.mode, uname=old.uname, gname=old.gname, uid=old.uid, gid=old.gid)

    def new_directories(self, known):
        new = set()
        for name in self.files:
            for parent in ancestors(name):
                if parent not in known:
                    new.add(parent)
        return sorted(new)

    def write(self, path, new_directories):
        """A set whose bytes depend only on its content: fixed owner, fixed
        time, sorted names, no time in the gzip header."""
        members = [("." + d, True, b"", 0o755, "root", "wheel", 0, 0) for d in new_directories]
        for name in sorted(self.files):
            f = self.files[name]
            members.append(("." + name, False, f.data, f.mode, f.uname, f.gname, f.uid, f.gid))
        with open(path, "wb") as handle:
            handle.write(gzip_bytes(tar_bytes(members)))


def read_back_site(path, site, new_directories, known_dirs):
    """Read the written set as the installer's tar would, and check that it
    holds what it should and nothing else. Returns a listing for the report."""
    listing = []
    seen_files, seen_dirs = {}, []
    with tarfile.open(path, "r:gz", encoding="utf-8", errors="strict") as tar:
        for info in tar:
            if not info.name.startswith("./") or info.name.endswith("//"):
                die(f"site set: odd member name {info.name!r}")
            name = "/" + info.name[2:].rstrip("/")
            if info.mtime != EPOCH or info.pax_headers:
                die(f"site set: {name} has a time or an extended header that is not fixed")
            if info.isdir():
                seen_dirs.append(name)
                if name in known_dirs:
                    die(f"site set: directory entry for {name}, which exists (tar would change its mode and owner)")
                if (info.mode, info.uname, info.gname, info.uid, info.gid) != (0o755, "root", "wheel", 0, 0):
                    die(f"site set: wrong header for the directory {name}")
                listing.append(f"d {info.mode:04o} {info.uname}:{info.gname} {info.uid}:{info.gid} 0 {name}\n")
            elif info.isreg():
                f = site.files.get(name)
                data = tar.extractfile(info).read()
                if f is None or data != f.data:
                    die(f"site set: {name} is not what was put in")
                if (info.mode, info.uname, info.gname, info.uid, info.gid) != (f.mode, f.uname, f.gname, f.uid, f.gid):
                    die(f"site set: wrong header for {name}")
                if info.mode & 0o6000:
                    die(f"site set: {name} is set-ID")
                seen_files[name] = True
                listing.append(f"- {info.mode:04o} {info.uname}:{info.gname} {info.uid}:{info.gid} "
                               f"{len(data)} {name} {hashlib.sha256(data).hexdigest()}\n")
            else:
                die(f"site set: {name} is neither a file nor a directory")
    if sorted(seen_files) != sorted(site.files) or seen_dirs != list(new_directories):
        die("site set: the members are not the ones that were meant")
    return "".join(listing)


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
    members = []
    for config in ("GENERIC", "GENERIC.MP"):
        members.append((config, True, b"", 0o700, "root", "wheel", 0, 0))
        members.append((config + "/Makefile", False, makefile, 0o600, "root", "wheel", 0, 0))
    return gzip_bytes(tar_bytes(members))


def patch_rc(text):
    """OpenBSD's /etc/rc with the early load (RC_EARLY) after the mounts and
    the two steps it moves taken out of their old place."""
    for anchor in (RC_MOUNTED, RC_LATE, RC_MOTD, RC_CHMOD):
        if text.count(anchor) != 1:
            die(f"/etc/rc of the release does not hold this exactly once: {anchor.strip()[:60]!r}")
    text = text.replace(RC_LATE, RC_LATE_NOW)
    text = text.replace(RC_MOTD, RC_MOTD_NOW)
    text = text.replace(RC_CHMOD, RC_CHMOD_NOW)
    return text.replace(RC_MOUNTED, RC_MOUNTED + RC_EARLY)


# ---- the table of /etc (decision CV) ------------------------------------------

ETC_CLASSES = os.path.join(ROOT, "scripts", "alpha", "etc-classes.conf")
ETC_KINDS = ("signed", "local", "runtime", "absent")


def read_etc_classes(path):
    """The hand-made part of the table: [(class, pattern)], class one of
    ETC_KINDS or "local-link". A pattern is a path under /etc that may end
    in "*". A local entry marked "need" gets a second row, ("need", path),
    after its own: the file must be there (decision GD)."""
    rows = []
    with open(path, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            words = line.split("#", 1)[0].split()
            if not words:
                continue
            if len(words) not in (2, 3) or words[0] not in ETC_KINDS or (len(words) == 3 and words[2] not in ("link", "need")):
                die(f"{path}:{number}: not 'CLASS PATH [link|need]'")
            kind, pattern = words[0], words[1]
            need = len(words) == 3 and words[2] == "need"
            if len(words) == 3:
                if kind != "local":
                    die(f"{path}:{number}: only a local entry can be a link, or be needed")
                if need and pattern.endswith("*"):
                    die(f"{path}:{number}: a needed entry is one path, not a pattern")
                if not need:
                    kind = "local-link"
            if not re.fullmatch(r"/etc/[A-Za-z0-9._/+-]+\*?", pattern):
                die(f"{path}:{number}: {pattern!r} is not a path under /etc (with '*' only at its end)")
            if any(pattern == other for _, other in rows):
                die(f"{path}:{number}: {pattern} is named twice")
            rows.append((kind, pattern))
            if need:
                rows.append(("need", pattern))
    return rows


def etc_class(rows, path):
    """The class the hand-made table gives `path`, or None."""
    for kind, pattern in rows:
        if path == pattern:
            return kind
        # A pattern's star stands for the rest of one name, as in rc.etc.
        if (pattern.endswith("*") and path.startswith(pattern[:-1])
                and "/" not in path[len(pattern) - 1:]):
            return kind
    return None


# Decision FU: the places outside /etc that a second signed table covers,
# because a line in a file there gives root at boot or at login: root's
# home directory, the crontabs and the jobs of at(1). "fixed": the
# directory itself is made immutable too, at every boot (rc.securelevel),
# so that root on a running host cannot add a crontab or a job of at(1)
# that would run until the next boot's check. cron(8) of OpenBSD 8.0 keeps
# its socket in /var/run (cron.sock), and nothing in the boot writes in
# these directories. The socket class below is from older cron(8), and
# nothing can be made there while the directory is immutable.
PATHS_ROOTS = (("/root", True), ("/var/cron/tabs", True), ("/var/cron/atjobs", True))
PATHS_SOCKET = "/var/cron/tabs/.sock"
# Decision GO: every directory under a checked place (the place itself
# too) is in its table with owner, group and mode, from the sets (or, for a
# directory the site set adds, as Site.write makes it), and the check at
# boot compares each exactly. A directory the table does not have fails.
# Cron's two must be as OpenBSD has them (group 66 is crontab; crontab(1)
# and at(1) are set-group-ID to it): a guard against reading the sets wrong.
PATHS_DIRS = (("/var/cron/tabs", "0:66:1730"), ("/var/cron/atjobs", "0:66:1770"))
SITE_DIR = "0:0:0755"


def dir_lines(dirs, roots):
    """The DIR lines of a table: every directory in `dirs` (path -> spec)
    that is one of `roots` or lies below one."""
    lines = []
    for path in sorted(dirs):
        if any(path == root or path.startswith(root + "/") for root in roots):
            if not re.fullmatch(r"/[A-Za-z0-9._/+@,-]+", path) or not re.fullmatch(r"\d+:\d+:[0-7]{4}", dirs[path]):
                die(f"{path!r} {dirs[path]!r}: a directory a table cannot hold")
            lines.append(f"DIR {path} {dirs[path]}\n")
    for root in roots:
        if root not in dirs:
            die(f"{root} is not a directory of the sets: its table cannot give its owner and mode")
    return lines


def under_paths_roots(path):
    return any(path.startswith(root + "/") for root, _ in PATHS_ROOTS)


def replay_runs_stale():
    """The files the gate's runs of the cell model were made from, by the
    hashes make.sh wrote beside them: the names of those that are other
    files now (or the list itself, if it names none)."""
    stale, names = [], 0
    with open(os.path.join(REPLAY_GATE, "made-from.sha256"), encoding="utf-8") as handle:
        for line in handle:
            match = re.fullmatch(r"([0-9a-f]{64})  ([\w./-]+)\n", line)
            if not match or match.group(2).startswith("/") or ".." in match.group(2).split("/"):
                return [f"made-from.sha256 has a line that is not a hash and a name: {line.strip()!r}"]
            names += 1
            path = os.path.join(CELL_MODEL, match.group(2))
            if not os.path.isfile(path) or sha256_file(path) != match.group(1):
                stale.append(match.group(2))
    return stale if names else ["made-from.sha256 names no file"]


def paths_manifest(files, links, dirs):
    """The second signed table /etc/pukara/rc.etc checks at boot: every
    file the sets put under PATHS_ROOTS, by content. Nothing else may be
    there but cron's socket."""
    if links:
        die(f"the sets have symbolic links under the roots of the second table: {sorted(links)}")
    lines = [f"ROOT {root}{' fixed' if fixed else ''}\n" for root, fixed in PATHS_ROOTS]
    for path in sorted(files):
        if not re.fullmatch(r"/[A-Za-z0-9._/+@,-]+", path):
            die(f"{path!r}: a name the second table cannot hold")
        lines.append(f"SHA256 ({path}) = {files[path]}\n")
    lines.append(f"CLASS socket {PATHS_SOCKET}\n")
    for path, spec in PATHS_DIRS:
        if dirs.get(path) != spec:
            die(f"{path} is {dirs.get(path)} in the sets, not {spec}: look at it again")
    lines.extend(dir_lines(dirs, [root for root, _ in PATHS_ROOTS]))
    return "".join(lines)


def etc_manifest(rows, files, links, dirs):
    """The signed table /etc/pukara/rc.etc checks at boot. `files`: path ->
    SHA-256 of every file the sets put under /etc; `links`: path -> target.
    A file or link that the hand-made table does not name is the release's
    own and is listed by content."""
    lines = ["ROOT /etc\n"]
    for path in sorted(files):
        if not re.fullmatch(r"/etc/[A-Za-z0-9._/+@,-]+", path):
            die(f"{path!r}: a name the table of /etc cannot hold")
        kind = etc_class(rows, path)
        if kind == "absent":
            die(f"{path} is in the sets, and scripts/alpha/etc-classes.conf says it must be absent")
        if kind is None:
            lines.append(f"SHA256 ({path}) = {files[path]}\n")
    for path in sorted(links):
        if not re.fullmatch(r"/etc/[A-Za-z0-9._/+@,-]+", path) or not re.fullmatch(r"[A-Za-z0-9._/+@,-]+", links[path]):
            die(f"{path!r} -> {links[path]!r}: a link the table of /etc cannot hold")
        kind = etc_class(rows, path)
        if kind == "absent":
            die(f"{path} is in the sets, and scripts/alpha/etc-classes.conf says it must be absent")
        if kind is None:
            lines.append(f"LINK ({path}) = {links[path]}\n")
        elif kind != "local-link":
            die(f"{path} is a link in the sets, and scripts/alpha/etc-classes.conf calls it {kind}, not 'local ... link'")
    lines += [f"CLASS {kind} {pattern}\n" for kind, pattern in rows if kind != "need"]
    lines += [f"NEED {pattern}\n" for kind, pattern in rows if kind == "need"]
    lines += dir_lines(dirs, ["/etc"])
    return "".join(lines)


PT_INTERP = 3


def has_interpreter(data):
    """Whether a 64-bit little-endian ELF file asks for a program
    interpreter (ld.so), i.e. is linked dynamically."""
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        die("not a 64-bit little-endian ELF file")
    e_phoff = struct.unpack_from("<Q", data, 32)[0]
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54)
    for index in range(e_phnum):
        if struct.unpack_from("<I", data, e_phoff + index * e_phentsize)[0] == PT_INTERP:
            return True
    return False


# ---- the boot loader ----------------------------------------------------------

# sbsign puts the time of signing into the signature (the PKCS#7 signingTime
# attribute), so two runs differ. This replaces time() for that one process.
TIME_SHIM = "#include <time.h>\ntime_t time(time_t *t) { if (t) *t = %d; return %d; }\n" % (EPOCH, EPOCH)


def sign_loader(loader, unsigned, signed):
    cc = shutil.which("cc") or shutil.which("gcc") or die("no C compiler: needed to fix the time sbsign signs with")
    with open(unsigned, "wb") as handle:
        handle.write(loader)
    scratch = tempfile.mkdtemp(prefix=".shim-", dir=OUT)
    try:
        source, shim = os.path.join(scratch, "time.c"), os.path.join(scratch, "time.so")
        write_text(source, TIME_SHIM)
        built = subprocess.run([cc, "-shared", "-fPIC", "-o", shim, source], capture_output=True, text=True)
        if built.returncode != 0:
            die(f"could not build the time shim: {built.stderr}")
        env = dict(os.environ, LD_PRELOAD=shim, LC_ALL="C", TZ="UTC")
        result = subprocess.run(
            ["sbsign", "--key", os.path.join(KEYS, "db.key"), "--cert", os.path.join(KEYS, "db.crt"),
             "--output", signed, unsigned], capture_output=True, text=True, env=env)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    if result.returncode != 0 or not os.path.exists(signed):
        die(f"sbsign failed: {result.stderr}")
    check = subprocess.run(["sbverify", "--cert", os.path.join(KEYS, "db.crt"), signed],
                           capture_output=True, text=True)
    if check.returncode != 0:
        die(f"the signed loader does not verify: {check.stderr}")
    return result.stdout + result.stderr + check.stdout + check.stderr


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--kernel", required=True, help="the kernel the image runs")
    parser.add_argument("--base-kernel", required=True, help="the rebuilt kernel without prototype patches")
    parser.add_argument("--ramdisk", required=True, help="bsd.rd made by make-ramdisk.sh (after build-kernel.sh --config RAMDISK_CD)")
    parser.add_argument("--userland", required=True, help="output directory of build-userland.sh")
    parser.add_argument("--vexec-mode", default="enforce", choices=("off", "report", "enforce"))
    parser.add_argument("--source-commit", default="unspecified",
                        help="the commit the scripts and prototypes come from (recorded in /etc/pukara/release)")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9a-zA-Z._+-]{1,80}", args.source_commit):
        die("--source-commit is not a commit name")

    release_sec = os.path.join(KEYS, "pukara-test-release.sec")
    release_pub = os.path.join(KEYS, "pukara-test-release.pub")
    for path in (release_sec, release_pub, os.path.join(KEYS, "db.key"), os.path.join(KEYS, "db.crt")):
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
    base = Scan()
    for name in upstream_sets:
        source = os.path.join(DL, name)
        if sha256_file(source) != locked(name):
            die(f"{source} is not the file upstream/SHA256.lock names")
        note(f"reading {name}")
        base.merge(scan_set(source, {"/usr/mdec/BOOTX64.EFI", "/etc/mail/smtpd.conf", "/etc/rc", "/etc/syslog.conf"}))
        shutil.copyfile(source, os.path.join(SETS, name))

    # ---- the boot loader, signed for Secure Boot ----------------------------
    loader = base.wanted.get("/usr/mdec/BOOTX64.EFI") or die("no /usr/mdec/BOOTX64.EFI in the base set")
    signed = os.path.join(OUT, "efi", "BOOTX64.EFI")
    write_text(os.path.join(REPORT, "sbsign.txt"),
               sign_loader(loader, os.path.join(OUT, "efi", "BOOTX64.unsigned.EFI"), signed))

    # ---- the site set ---------------------------------------------------------
    site = Site()
    site.add_tree(SITE_SRC, "/")
    with open(release_pub, "rb") as handle:
        site.add("/etc/signify/pukara-test-release.pub", handle.read())
    with open(signed, "rb") as handle:
        site.add("/usr/mdec/BOOTX64.EFI", handle.read())
    site.add("/usr/share/relink/kernel.tgz", noop_relink_kit())

    # Local mail still works; nothing listens for it on a network address.
    smtpd = base.wanted.get("/etc/mail/smtpd.conf")
    if smtpd is None:
        die("no /etc/mail/smtpd.conf in the base set")
    lines = smtpd.decode("utf-8").split("\n")
    if "listen on lo0" not in lines:
        die("smtpd.conf of the release has no 'listen on lo0' line: look at it again")
    lines[lines.index("listen on lo0")] = (
        "# PukaraBSD: no listener on the loopback address (decision AG and the\n"
        "# alpha's \"nothing listens\"); local mail goes through the socket above.")
    site.add("/etc/mail/smtpd.conf", "\n".join(lines))

    # /etc/rc loads the list for load-time verification early and fails
    # closed (RC_EARLY); the change is kept in the report for review.
    rc = base.wanted.get("/etc/rc")
    if rc is None:
        die("no /etc/rc in the base set")
    rc_text = rc.decode("utf-8")
    rc_new = patch_rc(rc_text)
    site.add("/etc/rc", rc_new)

    # /etc/syslog.conf with the line for the append-only log (decision CO),
    # as the release's own file, so that the table of /etc lists it by
    # content (install.site used to add the line on each machine).
    syslog_conf = base.wanted.get("/etc/syslog.conf")
    if syslog_conf is None:
        die("no /etc/syslog.conf in the base set")
    syslog_text = syslog_conf.decode("utf-8")
    if "/var/log/kernel" in syslog_text or not syslog_text.endswith("\n"):
        die("/etc/syslog.conf of the release already names /var/log/kernel, or does not end a line")
    site.add("/etc/syslog.conf", syslog_text + SYSLOG_LINE)
    write_text(os.path.join(REPORT, "rc.diff"), "".join(difflib.unified_diff(
        rc_text.splitlines(True), rc_new.splitlines(True), "etc/rc (OpenBSD 8.0)", "etc/rc (PukaraBSD)")))

    bin_dir = os.path.join(args.userland, "bin")
    programs = sorted(os.listdir(bin_dir)) if os.path.isdir(bin_dir) else []
    if "pukara-kctl" not in programs:
        die(f"{bin_dir}/pukara-kctl is missing: run build-userland.sh")
    # rc.vexec runs it before the table is closed, when a dynamically linked
    # program would load libraries that nothing checks yet.
    with open(os.path.join(bin_dir, "pukara-kctl"), "rb") as handle:
        if has_interpreter(handle.read(HEAD)):
            die(f"{bin_dir}/pukara-kctl is linked dynamically: build it with -static -pie (jobs/userland.sh)")
    for program in programs:
        path = os.path.join(bin_dir, program)
        if os.path.islink(path) or not os.path.isfile(path):
            die(f"{path} is not a plain file")
        with open(path, "rb") as handle:
            site.add(f"/usr/pukara/bin/{program}", handle.read(), 0o555)

    # The prototypes' own tests, to run on the booted image.
    tests = "/usr/pukara/share/tests"
    for script in ("cells-test.sh", "vexec-test.sh", "vexec-cache-test.sh"):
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

    # Decision GV: the boot test plays a fixed file of runs of the cell model
    # against the kernel. The runs are of one text of the model: if the model
    # changed since they were made, they are refused here, not played.
    stale = replay_runs_stale()
    if stale:
        die("the gate's runs of the cell model were made from another text of the model ("
            + ", ".join(stale) + f"): make them again with {os.path.relpath(REPLAY_GATE, ROOT)}/make.sh")
    agent = os.path.join(args.userland, "tests", "cell-replay-agent")
    if not os.path.isfile(agent) or os.path.islink(agent):
        die(f"{agent} is missing: run build-userland.sh")
    with open(agent, "rb") as handle:
        site.add(f"{tests}/cell-replay/cell-replay-agent", handle.read(), 0o555)
    with open(os.path.join(PROTO, "kernel-tools", "cell-replay.pl"), "rb") as handle:
        site.add(f"{tests}/cell-replay/cell-replay.pl", handle.read(), 0o555)
    for name in ("runs.jsonl", "control.jsonl"):
        with open(os.path.join(REPLAY_GATE, name), "rb") as handle:
            site.add(f"{tests}/cell-replay/{name}", handle.read(), 0o444)

    kernel_hash = sha256_file(args.kernel)
    base_kernel_hash = sha256_file(args.base_kernel)
    site.add("/etc/pukara/release", "".join(f"{k}={v}\n" for k, v in (
        ("name", "PukaraBSD"),
        ("version", "0.0-alpha"),
        ("status", "alpha prototype, signed with TEST keys, not for use"),
        ("openbsd_release", RELEASE),
        ("arch", ARCH),
        ("source_commit", args.source_commit),
        ("source_date_epoch", EPOCH),
        ("kernel_sha256", kernel_hash),
        ("base_kernel_sha256", base_kernel_hash),
    )))
    site.add("/etc/pukara/vexec.mode", args.vexec_mode + "\n")
    site.check_against(base)
    site.inherit(base)

    # Gate S2: the inventory of set-user-ID and set-group-ID files, one line
    # for each: MODE USER:GROUP PATH, MODE four octal digits. The site set adds
    # none (Site.add refuses one), and the boot test compares the installed
    # system with it. Hard links count: they are separate names for the file.
    setid = []
    for name, entry in base.files.items():
        if entry.mode & 0o6000:
            user, group = entry.uname or str(entry.uid), entry.gname or str(entry.gid)
            if any(c.isspace() for c in user + group):
                die(f"a set-ID file whose owner has a space cannot be written in the inventory: {name!r}")
            setid.append((name, entry.mode, user, group))
    setid.sort()
    inventory = "".join(f"{mode:04o} {user}:{group} {name}\n" for name, mode, user, group in setid)
    site.add("/etc/pukara/setuid.list", inventory)

    # The list for load-time verification: every file of the sets that can
    # be executed or mapped as code, by content. It is signed with the
    # release key, and rc.securelevel checks that before it hands the hashes
    # to the kernel. A file the site set replaces counts as what the site set
    # puts there.
    covered = {name: e for name, e in base.files.items() if name not in site.files}
    listed, judged = {}, []   # judged: (name, kind, elf)
    for name, e in covered.items():
        if runs_as_code(e.mode, e.elf):
            listed[name] = e.digest
            judged.append((name, e.kind, e.elf))
    for name, f in site.files.items():
        head = f.data[:HEAD]
        elf = elf_info(head)
        if runs_as_code(f.mode, elf):
            listed[name] = hashlib.sha256(f.data).hexdigest()
            judged.append((name, file_kind(head), elf))
    if len(listed) > MAX_HASHES:
        die(f"{len(listed)} files to list: pukara-kctl takes {MAX_HASHES} at most")
    manifest = "".join(f"SHA256 ({name}) = {listed[name]}\n" for name in sorted(listed))
    manifest_path = os.path.join(REPORT, "vexec.manifest")
    write_text(manifest_path, manifest)
    subprocess.run([signify(), "-S", "-s", release_sec, "-m", manifest_path,
                    "-x", manifest_path + ".sig"], check=True)
    site.add("/etc/pukara/vexec.manifest", manifest)
    with open(manifest_path + ".sig", "rb") as handle:
        site.add("/etc/pukara/vexec.manifest.sig", handle.read())

    # The table of /etc (decision CV): every file and link the sets put
    # there, with its class; signed, and checked at every boot by
    # /etc/pukara/rc.etc. Made last, so that it holds every other file of
    # the site set; the lists and their signatures are checked by signature
    # (class "signed").
    # Decision FR: a second copy of rc.conf.local, which install.site puts
    # back over what the installer added to the first.
    site.add("/etc/pukara/rc.conf.local", site.files["/etc/rc.conf.local"].data)
    # The second table (decision FU), before the table of /etc, which
    # holds it as a signed file.
    # Decision GO: the directories, as the installer leaves them: those of
    # the sets with their own owner and mode, and those the site set adds,
    # as Site.write makes them. Every directory under a checked place must
    # have an entry of its own in an archive (tar would choose the mode of
    # one that has none).
    known_dirs = base.all_dirs()
    table_dirs = dict(base.dirmodes)
    site_dirs = site.new_directories(known_dirs)
    table_dirs.update((name, SITE_DIR) for name in site_dirs)
    for name in known_dirs:
        if (name == "/etc" or name.startswith("/etc/") or under_paths_roots(name)) and name not in table_dirs:
            die(f"{name}: a directory of the sets without an entry of its own: its owner and mode are unknown")
    paths = paths_manifest(
        {name: e.digest for name, e in covered.items() if under_paths_roots(name)},
        {name: target for name, target in base.links.items() if under_paths_roots(name)}, table_dirs)
    if not re.search(r"^SHA256 \(/var/cron/tabs/root\) = ", paths, re.M) or \
            not re.search(r"^SHA256 \(/root/\.profile\) = ", paths, re.M):
        die("the sets have no /var/cron/tabs/root or no /root/.profile: the second table would cover nothing")
    paths_path = os.path.join(REPORT, "paths.manifest")
    write_text(paths_path, paths)
    subprocess.run([signify(), "-S", "-s", release_sec, "-m", paths_path,
                    "-x", paths_path + ".sig"], check=True)
    site.add("/etc/pukara/paths.manifest", paths)
    with open(paths_path + ".sig", "rb") as handle:
        site.add("/etc/pukara/paths.manifest.sig", handle.read())
    classes = read_etc_classes(ETC_CLASSES)
    etc_files = {name: e.digest for name, e in covered.items() if name.startswith("/etc/")}
    etc_files.update({name: hashlib.sha256(f.data).hexdigest()
                      for name, f in site.files.items() if name.startswith("/etc/")})
    etc_links = {name: target for name, target in base.links.items()
                 if name.startswith("/etc/") and name not in site.files}
    for path in ("/etc/pukara/etc.manifest", "/etc/pukara/etc.manifest.sig",
                 "/etc/pukara/paths.manifest", "/etc/pukara/paths.manifest.sig"):
        if etc_class(classes, path) != "signed":
            die(f"scripts/alpha/etc-classes.conf does not call {path} signed")
    table = etc_manifest(classes, etc_files, etc_links, table_dirs)
    table_path = os.path.join(REPORT, "etc.manifest")
    write_text(table_path, table)
    subprocess.run([signify(), "-S", "-s", release_sec, "-m", table_path,
                    "-x", table_path + ".sig"], check=True)
    site.add("/etc/pukara/etc.manifest", table)
    with open(table_path + ".sig", "rb") as handle:
        site.add("/etc/pukara/etc.manifest.sig", handle.read())

    site.check_against(base)
    new_directories = site.new_directories(known_dirs)
    if new_directories != site_dirs:
        die("the site set adds directories that the tables do not have (decision GO)")
    site_name = f"site{SHORT}.tgz"
    site_path = os.path.join(SETS, site_name)
    site.write(site_path, new_directories)
    write_text(os.path.join(REPORT, "site-set.txt"), read_back_site(site_path, site, new_directories, known_dirs))

    # ---- kernels --------------------------------------------------------------
    # The installer puts bsd.mp in place as /bsd on a machine with more than
    # one processor and keeps bsd as /bsd.sp; install.site renames that to
    # /bsd.base, the kernel to fall back to.
    shutil.copyfile(args.base_kernel, os.path.join(SETS, "bsd"))
    shutil.copyfile(args.kernel, os.path.join(SETS, "bsd.mp"))
    shutil.copyfile(args.ramdisk, os.path.join(SETS, "bsd.rd"))

    # ---- one signed list over everything --------------------------------------
    # install_files (install.sub) takes the list of sets from "ls" of this
    # directory and looks each up in the signed list, line for line.
    names = sorted([f"base{SHORT}.tgz", f"man{SHORT}.tgz", site_name, "bsd", "bsd.mp", "bsd.rd"])
    if sorted(os.listdir(SETS)) != names:
        die(f"{SETS} holds {sorted(os.listdir(SETS))}, not the sets")
    hash_list = "".join(f"SHA256 ({name}) = {sha256_file(os.path.join(SETS, name))}\n" for name in names)
    write_text(os.path.join(SETS, "SHA256"), hash_list)
    subprocess.run([signify(), "-S", "-e", "-s", release_sec, "-m", os.path.join(SETS, "SHA256"),
                    "-x", os.path.join(SETS, "SHA256.sig")], check=True)
    # Check it as the installer does: signify -Vep, the message written out.
    with tempfile.TemporaryDirectory(prefix="verify-") as scratch:
        message = os.path.join(scratch, "SHA256")
        subprocess.run([signify(), "-V", "-q", "-e", "-p", release_pub, "-x", os.path.join(SETS, "SHA256.sig"),
                        "-m", message], check=True)
        with open(message, encoding="utf-8") as handle:
            if handle.read() != hash_list:
                die("the message inside SHA256.sig is not SHA256")
    if sorted(os.listdir(SETS)) != sorted(names + ["SHA256", "SHA256.sig"]):
        die(f"{SETS} holds something besides the sets and their list")

    # ---- the gates' results ----------------------------------------------------
    write_text(os.path.join(REPORT, "setuid.list"), inventory)
    # Boot code in /usr/mdec (the boot loaders, the boot sector, vmboot) is read
    # by firmware, by the boot ROM or by the hypervisor, never run or mapped by
    # the system: it is not judged. (vmboot is a kernel-style image linked at
    # a fixed address; the 32-bit ones are ELF files of another class.)
    boot = sorted(n for n, k, e in judged if n.startswith(BOOT_CODE))
    judged = [(n, k, e) for n, k, e in judged if not n.startswith(BOOT_CODE)]
    examined = [(n, e[1], e[2]) for n, k, e in judged if e is not None and e[0]]
    unexamined = [n for n, k, e in judged if e is not None and not e[0]]
    bad = [(name, problems) for name, kind, problems in examined if problems]
    write_text(os.path.join(REPORT, "mitigations.txt"),
               f"ELF files examined: {len(examined)}\n"
               f"position-independent or shared: {sum(1 for _, kind, _ in examined if kind == ET_DYN)}\n"
               f"files with findings: {len(bad)}\n"
               + "".join(f"{name}: {'; '.join(problems)}\n" for name, problems in sorted(bad)))
    # What is not in that count, and what the findings are, by kind.
    other = Counter(k for n, k, e in judged if e is None)
    kinds = Counter(p for _, problems in bad for p in problems)
    write_text(os.path.join(REPORT, "mitigations-notes.txt"),
               f"on the verification list: {len(judged) + len(boot)} files\n"
               f"  boot code in {BOOT_CODE}, not run by the system, not judged: {len(boot)}\n"
               f"  ELF, examined: {len(examined)}\n"
               f"  ELF, not examined (not 64-bit little-endian, or headers out of reach): {len(unexamined)}\n"
               f"  not ELF, with an execute bit: scripts {other['script']}, other {other['other']}\n"
               + "".join(f"  {n}\n" for n in sorted(n for n, k, e in judged if e is None and k == "other"))
               + "findings by kind:\n"
               + "".join(f"  {count:5d}  {problem}\n" for problem, count in sorted(kinds.items()))
               + "".join(f"  not examined: {n}\n" for n in sorted(unexamined)))
    # Where the Git tree stood, for people: not part of any set.
    head = subprocess.run(["git", "-C", ROOT, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    dirty = subprocess.run(["git", "-C", ROOT, "status", "--porcelain", "--untracked-files=no"],
                           capture_output=True, text=True).stdout.strip()
    write_text(os.path.join(REPORT, "provenance.txt"),
               f"git HEAD: {head}\ntracked files changed: {'yes' if dirty else 'no'}\n"
               f"--source-commit: {args.source_commit}\n")
    summary = (
        f"sets: {' '.join(names)}\n"
        f"verification list: {len(listed)} files (the kernel takes {MAX_HASHES} at most)\n"
        f"set-ID files in the sets: {len(setid)}\n"
        f"ELF files examined: {len(examined)}; with findings: {len(bad)}\n"
        f"kernel (bsd.mp): {kernel_hash}\n"
        f"base kernel (bsd): {base_kernel_hash}\n"
        f"site set: {sha256_file(site_path)}\n")
    write_text(os.path.join(REPORT, "summary.txt"), summary)
    sys.stderr.write(summary)
    note(f"ok: {SETS}")


if __name__ == "__main__":
    main()
