#!/usr/bin/env python3
# Download OpenBSD packages for the builder guest, with everything they
# depend on, and accept each file only if its hash is in the package
# directory's SHA256.sig, verified under the release's package key stored in
# upstream/, and equals its line in upstream/SHA256.lock if there is one.
#
#   fetch-packages.py NAME...      e.g. fetch-packages.py rust
#
# The packages are build tools for the builder guest only (decision W: Rust
# is a build dependency). Nothing here is installed into a PukaraBSD image.
# pkg_add in the guest checks each package's own signature again.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import base64
import hashlib
import os
import re
import subprocess
import sys
import tarfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILD = os.environ.get("PUKARA_BUILD", os.path.join(ROOT, "build"))
UPSTREAM = os.path.join(ROOT, "upstream")
LOCK = os.path.join(UPSTREAM, "SHA256.lock")


def release():
    values = {}
    with open(os.path.join(UPSTREAM, "release")) as handle:
        for line in handle:
            line = line.strip()
            if line and not line.startswith("#"):
                key, _, value = line.partition("=")
                values[key] = value
    return values


REL = release()
RELEASE, SHORT, ARCH = REL["OPENBSD_RELEASE"], REL["OPENBSD_RELEASE_SHORT"], REL["OPENBSD_ARCH"]
MIRROR = os.environ.get("PUKARA_MIRROR", "https://cdn.openbsd.org/pub/OpenBSD")
BASE = f"{MIRROR}/{RELEASE}/packages/{ARCH}"
DEST = os.path.join(BUILD, "upstream", "packages")
PKG_KEY = os.path.join(UPSTREAM, f"openbsd-{SHORT}-pkg.pub")
NAME_OK = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._+-]{0,120}\.tgz$")


def die(message):
    print(f"fetch-packages.py: {message}", file=sys.stderr)
    sys.exit(1)


def fetch(url, out, limit):
    if os.path.exists(out):
        return
    print(f"fetch-packages.py: fetching {url}", file=sys.stderr)
    part = out + ".part"
    result = subprocess.run(
        ["curl", "--silent", "--show-error", "--location", "--proto", "=https",
         "--proto-redir", "=https", "--max-filesize", str(limit), "--retry", "3",
         "--output", part, "--write-out", "%{http_code}", url],
        capture_output=True, text=True)
    if result.returncode != 0 or result.stdout.strip() != "200":
        detail = ""
        if os.path.exists(part):
            with open(part, "rb") as handle:
                detail = handle.read(400).decode("utf-8", "replace")
            os.remove(part)
        die(f"download failed (HTTP {result.stdout.strip()}): {url}\n{result.stderr}{detail}")
    os.replace(part, out)


def sha256_of(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_lock():
    locked = {}
    if os.path.exists(LOCK):
        with open(LOCK) as handle:
            for line in handle:
                parts = line.split()
                if len(parts) == 2:
                    locked[parts[1]] = parts[0]
    return locked


def write_lock(locked):
    with open(LOCK + ".new", "w") as handle:
        for key in sorted(locked):
            handle.write(f"{locked[key]}  {key}\n")
    os.replace(LOCK + ".new", LOCK)


def signed_list():
    """The package directory's SHA256 list, after its signature verified."""
    sig = os.path.join(DEST, "SHA256.sig")
    fetch(f"{BASE}/SHA256.sig", sig, 64 << 20)
    result = subprocess.run(
        ["signify-openbsd", "-V", "-e", "-p", PKG_KEY, "-x", sig, "-m", "-"],
        capture_output=True)
    if result.returncode != 0:
        os.remove(sig)
        die(f"{BASE}/SHA256.sig does not verify under {PKG_KEY}; deleted")
    hashes = {}
    for line in result.stdout.decode().splitlines():
        # The package list gives each hash in base64, not in hexadecimal.
        match = re.match(r"^SHA256 \(([^)]+)\) = ([A-Za-z0-9+/]{43}=)$", line)
        if match:
            hashes[match.group(1)] = base64.b64decode(match.group(2), validate=True).hex()
    return hashes


def depends(path):
    """Package names from the @depend lines of a package's +CONTENTS. The
    packing list is the first member; nothing else is read."""
    names = []
    with tarfile.open(path, "r:gz") as tar:
        for member in tar:
            if member.name != "+CONTENTS":
                continue
            for raw in tar.extractfile(member).read().decode("utf-8", "replace").splitlines():
                if raw.startswith("@depend "):
                    # @depend pkgpath:pattern:default-package
                    names.append(raw.split(":")[-1].strip() + ".tgz")
            break
    return names


def main():
    wanted = sys.argv[1:]
    if not wanted:
        die("usage: fetch-packages.py NAME...")
    os.makedirs(DEST, exist_ok=True)
    hashes = signed_list()
    locked = read_lock()
    queue = []
    for stem in wanted:
        found = sorted(n for n in hashes if re.match(rf"^{re.escape(stem)}-[0-9][^-]*\.tgz$", n))
        if len(found) != 1:
            die(f"{stem}: expected one package in the signed list, found {found}")
        queue.append(found[0])
    done = []
    while queue:
        name = queue.pop(0)
        if name in done:
            continue
        if not NAME_OK.match(name) or name not in hashes:
            die(f"{name}: not a package in the signed list")
        out = os.path.join(DEST, name)
        fetch(f"{BASE}/{name}", out, 1 << 30)
        have = sha256_of(out)
        if have != hashes[name]:
            os.remove(out)
            die(f"{name}: hash {have} is not the signed {hashes[name]}; deleted")
        key = f"{RELEASE}/packages/{ARCH}/{name}"
        if key in locked and locked[key] != have:
            die(f"{key}: verified hash differs from the locked one; nothing accepted")
        locked[key] = have
        done.append(name)
        queue.extend(depends(out))
    write_lock(locked)
    with open(os.path.join(DEST, "LIST"), "w") as handle:
        handle.write("".join(name + "\n" for name in done))
    print(f"fetch-packages.py: ok: {len(done)} packages, signed and locked: {' '.join(done)}")


if __name__ == "__main__":
    main()
