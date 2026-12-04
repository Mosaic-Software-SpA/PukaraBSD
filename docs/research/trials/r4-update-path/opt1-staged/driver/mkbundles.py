#!/usr/bin/env python3
# Build the bundles of the r4-staged tests into $PUKARA_BUILD/work/r4/bundles:
# B2 (release 2 on 1: P-a, P-b), B3 (release 3 on 2: P-c), and the forged and
# malformed variants of U3 and U5, all with the trial's TEST keys (and one
# throwaway key for a forged signature). Writes facts.json for the drivers.
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile

SRC = "build/trials/r4-staged/src"
sys.path.insert(0, os.path.join(SRC, "scripts", "alpha"))
import importlib.util  # noqa: E402

_spec = importlib.util.spec_from_file_location("make_update", os.path.join(SRC, "scripts/alpha/make-update.py"))
mu = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mu)

BUILD = os.environ["PUKARA_BUILD"]
OUT = os.path.join(BUILD, "work", "r4", "bundles")
REL = os.path.join(BUILD, "release")
SETS = os.path.join(REL, "8.0", "amd64")
facts = {}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def write(name, data):
    with open(os.path.join(OUT, name), "wb") as handle:
        handle.write(data)
    facts.setdefault("bundles", {})[name] = {"sha256": sha(data), "size": len(data)}
    return data


def site_member(name):
    with tarfile.open(os.path.join(SETS, "site80.tgz"), "r:gz") as tar:
        return tar.extractfile("." + name).read()


def members(data):
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:") as tar:
        return [(i.name, tar.extractfile(i).read()) for i in tar if i.isreg()]


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    list1 = mu.read_list(os.path.join(REL, "report", "vexec.manifest"))
    info1 = site_member("/etc/pukara/release")

    # P-a: check-sysctl.sh version 2; P-b: the probe.
    with open(os.path.join(SRC, "scripts/alpha/site/usr/pukara/libexec/check-sysctl.sh"), "rb") as h:
        old = h.read()
    anchor = b"export PATH\n"
    assert old.count(anchor) == 1
    pa = old.replace(anchor, anchor + b'echo "check-sysctl version 2"\n')
    pb = b"#!/bin/sh\necho 'update probe v1'\n"
    f2 = [mu.File("/usr/pukara/libexec/check-sysctl.sh", pa, 0o755),
          mu.File("/usr/pukara/bin/pkr-update-probe", pb, 0o555)]
    b2, h2, l2 = mu.make(2, 1, list1, f2, info1)
    write("b2.tar", b2)
    b2again, _, _ = mu.make(2, 1, list1, f2, info1)
    facts["b2_deterministic"] = b2again == b2
    facts["b2"] = {"header_sha256": sha(h2), "list_sha256": sha(l2), "pa_sha256": sha(pa), "pb_sha256": sha(pb),
                   "old_check_sysctl_sha256": list1["/usr/pukara/libexec/check-sysctl.sh"],
                   "header": h2.decode()}
    with tarfile.open(fileobj=io.BytesIO(b2), mode="r:") as tar:
        probe = tar.getmember(f"o/{sha(pb)}")
        facts["b2"]["probe_offset"] = probe.offset_data
    rel_hash = next(l.split()[1] for l in h2.decode().splitlines() if l.endswith(" /etc/pukara/release"))
    info2 = dict(members(b2))["o/" + rel_hash]
    with open(os.path.join(OUT, "b2.list"), "wb") as h:
        h.write(l2)
    list2 = mu.read_list(os.path.join(OUT, "b2.list"))

    # P-c: the kernel with one letter of its version string changed.
    with open(os.path.join(BUILD, "work", "inputs", "bsd.mp"), "rb") as h:
        kernel = h.read()
    needle = b"PukaraBSD 0.0-alpha+prototype"
    assert kernel.count(needle) == 1, kernel.count(needle)
    at = kernel.index(needle) + len(b"PukaraBSD 0.0-alph")
    pc = kernel[:at] + b"A" + kernel[at + 1:]
    facts["pc"] = {"offset": at, "old_sha256": sha(kernel), "new_sha256": sha(pc),
                   "version": "PukaraBSD 0.0-alphA+prototype"}
    b3, h3, l3 = mu.make(3, 2, list2, [mu.File("/bsd", pc, 0o600)], info2)
    write("b3.tar", b3)
    facts["b3"] = {"header_sha256": sha(h3), "list_sha256": sha(l3)}

    m2 = members(b2)
    hdr2, sig2 = m2[0][1], m2[1][1]
    objs2 = {n[2:]: d for n, d in m2[2:]}

    # U3a: forged. a1 another key's signature; a2 changed header, old
    # signature; a3 no signature.
    with tempfile.TemporaryDirectory() as scratch:
        sec = os.path.join(scratch, "x.sec")
        subprocess.run([mu.mr.signify(), "-G", "-n", "-c", "throwaway trial key", "-p",
                        os.path.join(scratch, "x.pub"), "-s", sec], check=True)
        write("a1-wrongkey.tar", mu.bundle(hdr2, mu.sign(hdr2, sec), objs2))
    evil = b"#!/bin/sh\necho 'forged probe'\n"
    hdr_evil = hdr2.replace(f"file {sha(pb)} {len(pb)} ".encode(), f"file {sha(evil)} {len(evil)} ".encode())
    assert hdr_evil != hdr2
    write("a2-changed-header.tar", mu.bundle(hdr_evil, sig2, dict(objs2, **{sha(evil): evil})))
    write("a3-nosig.tar", mu.tar_bytes([("header", hdr2)] + [(f"o/{h}", objs2[h]) for h in sorted(objs2)]))

    # U3d. d1 symbolic links in the archive.
    fake = "0" * 63 + "1"
    write("d1a-symlink-member.tar", mu.tar_bytes(m2 + [(f"o/{fake}", None, "/etc/master.passwd")]))
    write("d1b-symlink-dir.tar", mu.tar_bytes([("o", None, "/etc")] + m2))

    def signed_variant(name, edit_files=None, **kw):
        files = list(f2)
        if edit_files:
            files = edit_files(files)
        new_list = mu.list_text(dict(list1, **{f.path: f.digest for f in files if f.listed})).encode()
        lsig = mu.sign(new_list)
        hdr = mu.header_text(2, 1, files, new_list, lsig, **kw)
        objs = {f.digest: f.data for f in files}
        objs[sha(new_list)], objs[sha(lsig)] = new_list, lsig
        write(name, mu.bundle(hdr, mu.sign(hdr), objs))

    # d2 bad paths in a genuinely signed header (make-update.py refuses to
    # build these; File objects are made by hand).
    def with_path(path):
        def edit(files):
            f = mu.File("/usr/pukara/bin/pkr-update-probe", pb, 0o555)
            f.path = path
            return [files[0], f]
        return edit
    signed_variant("d2a-traversal.tar", with_path("/usr/pukara/../../etc/rc"))
    signed_variant("d2b-var.tar", with_path("/var/x"))
    signed_variant("d2c-record.tar", with_path("/etc/pukara/applied-release"))
    # d4 a signed list as a bundle; d5 the release manifest as a bundle.
    with open(os.path.join(REL, "report", "vexec.manifest"), "rb") as h:
        lst = h.read()
    with open(os.path.join(REL, "report", "vexec.manifest.sig"), "rb") as h:
        lsig = h.read()
    write("d4-list-as-bundle.tar", mu.tar_bytes([("header", lst), ("header.sig", lsig)]))
    with open(os.path.join(SETS, "SHA256"), "rb") as h:
        man = h.read()
    with open(os.path.join(SETS, "SHA256.sig"), "rb") as h:
        msig = b"".join(h.read().splitlines(True)[:2])
    write("d5-manifest-as-bundle.tar", mu.tar_bytes([("header", man), ("header.sig", msig)]))
    # d6 wrong purpose, wrong architecture (both signed).
    signed_variant("d6a-purpose.tar", purpose="vexec-list")
    signed_variant("d6b-arch.tar", arch="arm64")
    # d11 a list that does not list the new probe (list and header signed).
    files = list(f2)
    new_list = mu.list_text(dict(list1, **{f2[0].path: f2[0].digest})).encode()
    ls11 = mu.sign(new_list)
    hdr = mu.header_text(2, 1, files, new_list, ls11)
    objs = {f.digest: f.data for f in files}
    objs[sha(new_list)], objs[sha(ls11)] = new_list, ls11
    write("d11-inconsistent.tar", mu.bundle(hdr, mu.sign(hdr), objs))

    with open(os.path.join(OUT, "facts.json"), "w") as h:
        json.dump(facts, h, indent=1, sort_keys=True)
    print(json.dumps({k: v for k, v in facts.items() if k != "bundles"}, indent=1)[:1500])
    for name, v in sorted(facts["bundles"].items()):
        print(f"{name:28s} {v['size']:>10d} {v['sha256'][:16]}")


if __name__ == "__main__":
    main()
