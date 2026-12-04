#!/usr/bin/env python3
# U4 of trial r4-staged: the power is cut during the apply, at the console
# markers K1 to K7; K8 the maintenance stop and its recovery. Then the timing
# runs of U6 in single-user mode. Run under vmslot. Each K run is a fresh
# qcow2 layer over a base layer that has the bundle staged; the power cut is
# QEMU stopped by SIGTERM right after the host saw the marker line (the guest
# runs on for the few milliseconds that takes).
import io
import json
import os
import sys
import tarfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r4drv  # noqa: E402

BUILD = r4drv.BUILD
B = os.path.join(BUILD, "work", "r4", "bundles")
FACTS = json.load(open(os.path.join(B, "facts.json")))
REL = os.path.join(BUILD, "release")
IMAGE = os.path.join(BUILD, "images", "pukara.qcow2")
st = r4drv.stamp()
work = os.path.join(r4drv.WORK, f"u4-{st}")
log = r4drv.Log(os.path.join(work, "u4.log"))
results = []
TOOL = "/usr/pukara/sbin/pkr-update"
KCTL = "/usr/pukara/bin/pukara-kctl"
IN = "/tmp/pkr-in"
only = set(sys.argv[1:])     # e.g. K1 K7: run only these


def sha_file(path):
    return r4drv.subprocess.run(["sha256sum", path], capture_output=True, text=True, check=True).stdout.split()[0]


def header_of(bundle):
    with tarfile.open(os.path.join(B, bundle), "r:") as tar:
        return tar.extractfile("header").read().decode()


def files_of(header):
    out = {}
    for line in header.splitlines():
        f = line.split()
        if f[0] == "file":
            out[f[7]] = f[1]
        elif f[0] == "list":
            out["/etc/pukara/vexec.manifest"] = f[1]
        elif f[0] == "list-sig":
            out["/etc/pukara/vexec.manifest.sig"] = f[1]
    return out


# What each release has at the paths the bundles touch.
r1_info = r4drv.subprocess.run(["sh", "-c", f"tar -xzOf {REL}/8.0/amd64/site80.tgz ./etc/pukara/release | sha256sum"],
                               capture_output=True, text=True, check=True).stdout.split()[0]
R = {1: {"/usr/pukara/libexec/check-sysctl.sh": FACTS["b2"]["old_check_sysctl_sha256"],
         "/usr/pukara/bin/pkr-update-probe": "MISSING",
         "/etc/pukara/release": r1_info,
         "/etc/pukara/vexec.manifest": sha_file(os.path.join(REL, "report", "vexec.manifest")),
         "/etc/pukara/vexec.manifest.sig": sha_file(os.path.join(REL, "report", "vexec.manifest.sig")),
         "/bsd": FACTS["pc"]["old_sha256"]}}
R[2] = dict(R[1], **files_of(header_of("b2.tar")))
R[3] = dict(R[2], **files_of(header_of("b3.tar")))
PATHS = sorted(R[1])
log(f"U4 {st}; expected hashes per release:\n" + json.dumps(R, indent=1))


def check(test, ok, text):
    results.append({"test": test, "ok": bool(ok), "text": text})
    log(f"CHECK {test}: {'PASS' if ok else 'FAIL'}: {text}")


def save(machines):
    with open(os.path.join(work, "u4-results.json"), "w") as h:
        json.dump({"stamp": st, "results": results,
                   "timelines": {m.label: m.timeline for m in machines}}, h, indent=1)


machines = []


def machine(label, overlay, disks=True):
    files = {n: os.path.join(B, n) for n in ("b2.tar", "b3.tar")}
    extra = [r4drv.in_disk(os.path.join(work, f"in-{label}.img"), files)] if disks else []
    m = r4drv.Machine(f"r4-u4-{label}", overlay, extra_disks=extra)
    machines.append(m)
    return m


def boot(m, expect, **kw):
    outcome = m.boot_watch(**kw)
    t = m.timeline[-1]
    log(f"--- {m.label} boot {t['boot']}: {outcome}; kernel {t.get('kernel')} s, end {t.get('end')} s; "
        f"console {t['console']}")
    for when, line in m.markers:
        log(f"    [{when:6.1f} s] pukara-update: {line}")
    if outcome != expect:
        raise RuntimeError(f"{m.label} boot {t['boot']} ended in {outcome}, expected {expect}")
    return outcome


def sh(m, cmd, timeout=600):
    return log.cmd(m, cmd, timeout)


def state(m, test, allowed):
    """Read the state after a cut and the boot after it; check it is one
    release, whole, and the system runs as it should."""
    _, out = sh(m, "sed -n 1p /etc/pukara/applied-release; for f in " + " ".join(PATHS) +
                "; do if [ -f $f ]; then echo \"$f $(sha256 -q $f)\"; else echo \"$f MISSING\"; fi; done")
    lines = out.splitlines()
    rel = int(lines[0].split()[1]) if lines and lines[0].startswith("release ") else None
    got = dict(l.split(" ", 1) for l in lines[1:] if " " in l)
    check(test, rel in allowed, f"applied-release is {rel} (allowed {sorted(allowed)})")
    if rel in R:
        wrong = [p for p in PATHS if got.get(p) != R[rel][p]]
        check(test, not wrong, f"every touched path has release {rel}'s content" +
              (f"; differ: {wrong}" if wrong else ""))
    _, out = sh(m, "signify -V -q -p /etc/signify/pukara-test-release.pub -x /etc/pukara/vexec.manifest.sig "
                "-m /etc/pukara/vexec.manifest && echo LIST-VERIFIES; " + f"{KCTL} vexec-status; "
                "echo securelevel=$(sysctl -n kern.securelevel); "
                "ls /etc/pukara/update.journal /bsd.pkr-new /etc/pukara/*.pkr-new /usr/pukara/*/*.pkr-new "
                "/var/pukara/staged/bundle.tar 2>/dev/null | wc -l | sed 's/^ */leftovers=/'; "
                "ls /var/pukara/refused | wc -l | sed 's/^ */refused-kept=/'; sysctl -n kern.version | head -1")
    check(test, "LIST-VERIFIES" in out, "the installed list verifies with the release key")
    check(test, "mode=enforce" in out and "refused=0" in out, "vexec: enforce, refused=0")
    check(test, "securelevel=2" in out, "securelevel 2")
    check(test, "leftovers=0" in out, "no journal, no *.pkr-new, nothing staged")
    s, ci = sh(m, "/usr/pukara/libexec/check-immutable.sh")
    check(test, s == 0, f"check-immutable.sh exits {s}")
    return rel, out


def run_k(name, base, kill_at, allowed, expect_after=("login",)):
    if only and name not in only:
        return
    log(f"===== {name}: cut at {kill_at!r}")
    m = machine(name, r4drv.layer(os.path.join(work, f"{name}.qcow2"), base), disks=False)
    try:
        boot(m, "killed", kill_at=kill_at)
        check(name, True, f"power cut after the marker {m.timeline[-1].get('killed_at')!r}")
        for i, expect in enumerate(expect_after):
            boot(m, expect)
            if i == 0:
                check(name, any("cut" in l or "applied" in l or "nothing staged" in l for _, l in m.markers),
                      "the boot after the cut says what it found: " + " | ".join(l for _, l in m.markers))
        rel, out = state(m, name, allowed)
        if name == "K7":
            check(name, FACTS["pc"]["version"] in out, "the running kernel is B3's (kern.version alphA)")
        m.poweroff()
    except Exception as error:   # noqa: BLE001 - a failed run is a result
        check(name, False, f"the run broke off: {error}")
        try:
            m.vm.stop()
        except Exception:
            pass


try:
    # ---- base layers ------------------------------------------------------------
    base2 = r4drv.layer(os.path.join(work, "base2.qcow2"), IMAGE)
    m = machine("base2", base2)
    boot(m, "login")
    m.unpack_in()
    s, out = sh(m, f"{TOOL} stage {IN}/b2.tar; echo status=$?; {TOOL} status; df -k / /var /usr")
    if "status=0" not in out:
        raise RuntimeError("B2 did not stage")
    m.poweroff()
    base3 = r4drv.layer(os.path.join(work, "base3.qcow2"), base2)
    if not only or "K7" in only or "T" in only:
        m = machine("base3", base3)
        boot(m, "login")
        rel, _ = state(m, "base3", {2})
        m.unpack_in()
        s, out = sh(m, f"{TOOL} stage {IN}/b3.tar; echo status=$?; df -k / /var /usr")
        if "status=0" not in out:
            raise RuntimeError("B3 did not stage")
        m.poweroff()
    save(machines)

    # ---- K1 to K7 -------------------------------------------------------------------
    run_k("K1", base2, r"^an update is staged: verifying", {1, 2})
    run_k("K2", base2, r"^prepared 1/", {1, 2})
    run_k("K3", base2, r"^commit point", {2})
    run_k("K4", base2, r"^switched 1/", {2})
    run_k("K5", base2, r"^list installed", {2})
    run_k("K6", base2, r"^release 2 recorded", {2})
    run_k("K7", base3, r"^switched [0-9]+/[0-9]+ /bsd$", {3}, expect_after=("rebooted", "login"))
    save(machines)

    # ---- K8: maintenance stop, then the documented recovery ------------------------
    if not only or "K8" in only:
        log("===== K8: cut like K4; single-user: remove the staged bundle; boot")
        m = machine("K8", r4drv.layer(os.path.join(work, "K8.qcow2"), base2))
        boot(m, "killed", kill_at=r"^switched 1/")
        boot(m, "single-user", single_user=True)
        sh(m, "fsck -p 2>&1 | tail -2; mount -uw / && mount -a; cat /etc/pukara/update.journal | head -3; "
              "rm -f /var/pukara/staged/bundle.tar; ls -l /var/pukara/staged", timeout=900)
        m.poweroff()
        boot(m, "single-user")
        check("K8", any("CANNOT COMPLETE THE UPDATE TO RELEASE 2" in l for _, l in m.markers),
              "the boot stops with a console line that says it cannot complete the update to release 2")
        check("K8", any("single-user" in l for _, l in m.markers),
              "and that it stops in single-user mode; it did not reach a login prompt")
        _, out = sh(m, "sysctl -n kern.securelevel; " + f"{KCTL} vexec-status; tail -5 /var/log/pukara-update.log; "
                    "cat /var/pukara/last-boot; " + f"{TOOL} status")
        check("U7-K8", "CANNOT COMPLETE" in out and "result maintenance" in out,
              "the stop is in /var/log/pukara-update.log and in /var/pukara/last-boot")
        # The recovery the console names: put the same bundle back, reboot.
        m.unpack_in()
        sh(m, f"cp {IN}/b2.tar /var/pukara/staged/bundle.tar && ls -l /var/pukara/staged")
        m.poweroff()
        boot(m, "login")
        check("K8-recovery", any("finishing it" in l for _, l in m.markers) and
              any("applied (finished after a cut)" in l for _, l in m.markers),
              "with the bundle back, the next boot finishes the apply")
        state(m, "K8-recovery", {2})
        m.poweroff()
        save(machines)

    # ---- U6: what the apply step costs, timed by hand in single-user mode -----------
    # A layer over base3 (release 2 applied, B3 staged), booted single-user so
    # that /etc/rc does not run: verify B3, apply it, then the nothing-staged
    # path that every boot runs, three times.
    if not only or "T" in only:
        log("===== U6 timing (single-user, securelevel 0)")
        m = machine("timing", r4drv.layer(os.path.join(work, "timing.qcow2"), base3), disks=False)
        boot(m, "single-user", single_user=True)
        sh(m, "fsck -p 2>&1 | tail -2; mount -uw / && mount -a", timeout=900)
        sh(m, f"time sh {TOOL} verify /var/pukara/staged/bundle.tar", timeout=900)
        sh(m, f"df -k / /var; time sh {TOOL} boot; echo status=$?; df -k / /var; ls /var/pukara/staged", timeout=900)
        for i in range(3):
            sh(m, f"time sh {TOOL} boot; echo status=$?", timeout=900)
        m.poweroff()
        save(machines)
finally:
    save(machines)
    fails = [r for r in results if not r["ok"]]
    log(f"done: {len(results)} checks, {len(fails)} failed; results {os.path.join(work, 'u4-results.json')}")
