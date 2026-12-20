#!/usr/bin/env python3
"""R9-M inputs, made on the host from OpenBSD 8.0's base set.

    make-inputs.py OUTDIR

Writes OUTDIR/relink-usr.tgz: every member of base80.tgz under
./usr/share/relink/usr (the library and program relink kits that the
alpha's install.site removes), with the set's own names, modes, owners and
times. Writes OUTDIR/relink-usr.sha256: the SHA-256 of each file member.
base80.tgz is first checked against upstream/SHA256.lock of the worktree,
the hash that fetch-release.sh verified against the 8.0 SHA256.sig.
Run with python3 -I from the trial's worktree, PUKARA_BUILD set (. env.sh)."""

import hashlib
import io
import os
import sys
import tarfile

build = os.environ["PUKARA_BUILD"]
out = os.path.abspath(sys.argv[1])
os.makedirs(out, exist_ok=True)
base = os.path.join(build, "upstream", "base80.tgz")
lock = os.path.join(os.getcwd(), "upstream", "SHA256.lock")

want = None
with open(lock) as handle:
    for line in handle:
        parts = line.split()
        if len(parts) == 2 and parts[1].endswith("/base80.tgz"):
            want = parts[0]
digest = hashlib.sha256()
with open(base, "rb") as handle:
    for block in iter(lambda: handle.read(1 << 20), b""):
        digest.update(block)
have = digest.hexdigest()
if want is None or have != want:
    sys.exit(f"base80.tgz: hash {have} is not the locked {want}")
print(f"base80.tgz {have} (matches {lock})")

prefix = "./usr/share/relink/usr"
lines = []
count = 0
with tarfile.open(base, "r:gz") as src, \
        tarfile.open(os.path.join(out, "relink-usr.tgz"), "w:gz", format=tarfile.USTAR_FORMAT) as dst:
    for member in src:
        if member.name != prefix and not member.name.startswith(prefix + "/"):
            continue
        if member.isfile():
            data = src.extractfile(member).read()
            lines.append(f"SHA256 ({member.name[1:]}) = {hashlib.sha256(data).hexdigest()}\n")
            dst.addfile(member, io.BytesIO(data))
        elif member.isdir():
            dst.addfile(member)
        else:
            sys.exit(f"unexpected member type: {member.name}")
        count += 1
with open(os.path.join(out, "relink-usr.sha256"), "w") as handle:
    handle.writelines(lines)
print(f"{count} members, {len(lines)} files -> {out}/relink-usr.tgz")
