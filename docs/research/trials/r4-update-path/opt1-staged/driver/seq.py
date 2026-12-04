#!/usr/bin/env python3
# The main r4-staged sequence on one throwaway layer over the trial image:
# T1, U3 (a to d), U1, U2, U5, U7 and L1 to L3, boot after boot. Run under
# vmslot. Every check is logged with the command and its output; the verdicts
# go to seq-results.json beside the log.
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r4drv  # noqa: E402

B = os.path.join(r4drv.BUILD, "work", "r4", "bundles")
FACTS = json.load(open(os.path.join(B, "facts.json")))
REL = os.path.join(r4drv.BUILD, "release")
st = r4drv.stamp()
work = os.path.join(r4drv.WORK, f"seq-{st}")
log = r4drv.Log(os.path.join(work, "seq.log"))
results = []
TOOL = "/usr/pukara/sbin/pkr-update"
CS = "/usr/pukara/libexec/check-sysctl.sh"
PROBE = "/usr/pukara/bin/pkr-update-probe"
KCTL = "/usr/pukara/bin/pukara-kctl"
IN = "/tmp/pkr-in"


def check(test, ok, text):
    results.append({"test": test, "ok": bool(ok), "text": text})
    log(f"CHECK {test}: {'PASS' if ok else 'FAIL'}: {text}")


def save():
    with open(os.path.join(work, "seq-results.json"), "w") as h:
        json.dump({"stamp": st, "results": results, "timeline": m.timeline}, h, indent=1)


def sh(cmd, timeout=600):
    return log.cmd(m, cmd, timeout)


def boot(expect="login", **kw):
    outcome = m.boot_watch(**kw)
    t = m.timeline[-1]
    log(f"--- boot {t['boot']}: {outcome}; kernel {t.get('kernel')} s, end {t.get('end')} s; "
        f"console {t['console']}")
    for when, line in m.markers:
        log(f"    [{when:6.1f} s] pukara-update: {line}")
    if outcome != expect:
        check("boot", False, f"boot {t['boot']} ended in {outcome}, expected {expect}")
        save()
        sys.exit(1)
    return outcome


def marker(text):
    return any(text in line for _, line in m.markers)


def unchanged(test):
    """The system is still release 1: record, check-sysctl, no probe, list."""
    _, out = sh(f"cat /etc/pukara/applied-release; sha256 -q {CS} /etc/pukara/vexec.manifest; "
                f"ls {PROBE} 2>&1; stat -f '%f' {CS}; {KCTL} vexec-status; sysctl -n kern.securelevel")
    ok = ("release 1" in out and FACTS["b2"]["old_check_sysctl_sha256"] in out
          and OLD_LIST in out and "No such file" in out and "mode=enforce" in out and "refused=0" in out
          and out.strip().endswith("2"))
    check(test, ok, "still release 1: record, check-sysctl hash, list hash, no probe, enforce, refused=0, securelevel 2")


def state_files():
    sh(f"ls -lo {CS} {PROBE} /etc/pukara /bsd 2>&1; stat -f '%f %N' / /etc/pukara /usr/pukara "
       "/usr/pukara/bin /usr/pukara/libexec /usr/pukara/sbin; ls /var/pukara/staged /var/pukara/refused")


OLD_LIST = r4drv.subprocess.run(["sha256sum", os.path.join(REL, "report", "vexec.manifest")],
                                capture_output=True, text=True).stdout.split()[0]
bundles = {n: os.path.join(B, n) for n in sorted(os.listdir(B)) if n.endswith(".tar")}
overlay = r4drv.layer(os.path.join(work, "seq.qcow2"), os.path.join(r4drv.BUILD, "images", "pukara.qcow2"))
disk = r4drv.in_disk(os.path.join(work, "in.img"), bundles)
m = r4drv.Machine("r4-seq", overlay, extra_disks=[disk])
log(f"r4-staged sequence {st}; layer {overlay}")

try:
    # ---- boot 1: T1, runtime refusals, U3c, U3d, L2, L3 ---------------------
    boot()
    check("T1", marker("nothing staged; release 1"), "the apply step printed one line: nothing staged, release 1")
    _, out = sh("stat -f '%f %N' /etc/pukara /usr/pukara /usr/pukara/bin /usr/pukara/libexec /usr/pukara/sbin "
                "/etc/pukara/applied-release /etc/pukara/vexec.manifest /etc/pukara/vexec.mode " + TOOL)
    check("T1", all(int(l.split()[0]) & 131072 for l in out.splitlines() if l.strip()),
          "protected directories, /etc/pukara files and the tool carry schg")
    for gate in ("check-immutable", "check-sysctl", "check-setuid", "check-listening"):
        s, out = sh(f"/usr/pukara/libexec/{gate}.sh")
        check("T1", s == 0, f"gate {gate} exits {s}")
    sh(f"{KCTL} vexec-status; {TOOL} status; mount; df -k / /var /usr /tmp; cat /var/log/pukara-update.log")
    m.unpack_in()
    # Runtime refusals by the staging tool (same verification as at boot).
    expect = {"a1-wrongkey.tar": "signature", "a2-changed-header.tar": "signature", "a3-nosig.tar": "member",
              "d1a-symlink-member.tar": "member", "d1b-symlink-dir.tar": "member",
              "d2a-traversal.tar": "path not allowed", "d2b-var.tar": "path not allowed",
              "d2c-record.tar": "path not allowed", "d4-list-as-bundle.tar": "not a pukara-update bundle",
              "d5-manifest-as-bundle.tar": "not a pukara-update bundle", "d6a-purpose.tar": "purpose",
              "d6b-arch.tar": "architecture", "d11-inconsistent.tar": "does not list it",
              "b3.tar": "built on release 2"}
    for name, why in expect.items():
        test = {"a": "U3a", "d": "U3d", "b": "U3d-d12"}[name[0]]
        s, out = sh(f"{TOOL} stage {IN}/{name}; echo status=$?; ls /var/pukara/staged")
        check(test, "status=1" in out and "REFUSED" in out and why in out and "bundle.tar" not in out,
              f"stage {name}: refused ({why!r} in the reason), nothing staged")
    sh("grep pkr-update /var/log/messages | tail -3; tail -3 /var/log/pukara-update.log")
    # U3c: a flagged file replaced directly, and the positive control.
    sh("printf '#!/bin/sh\\necho forged\\n' >/usr/pukara/test-work/evil.sh; chmod 755 /usr/pukara/test-work/evil.sh")
    for label, f in (("flagged", CS), ("control", "/usr/pukara/test-work/ctl.sh")):
        if label == "control":
            sh(f"cp {CS} {f}; stat -f '%f %N' {f}")
        _, out = sh(f"f={f}; h0=$(sha256 -q $f); "
                    "cp /usr/pukara/test-work/evil.sh $f; echo cp=$?; rm -f /usr/pukara/test-work/e2; "
                    "ln /usr/pukara/test-work/evil.sh /usr/pukara/test-work/e2; mv /usr/pukara/test-work/e2 $f; echo mv=$?; "
                    "ln -f $f /usr/pukara/test-work/hl; echo ln=$?; rm -f /usr/pukara/test-work/hl; "
                    "chflags noschg $f; echo chflags=$?; rm -f $f; echo rm=$?; "
                    "[ -e $f ] && h1=$(sha256 -q $f); echo same=$([ \"$h0\" = \"$h1\" ] && echo yes || echo no); "
                    "stat -f '%f' $f 2>&1")
        codes = {k: v for k, v in (x.split("=", 1) for x in out.split() if x.split("=")[0] in
                                   ("cp", "mv", "ln", "chflags", "rm", "same"))}
        if label == "flagged":
            check("U3c", all(codes.get(k) == "1" for k in ("cp", "mv", "ln", "chflags", "rm"))
                  and codes.get("same") == "yes" and out.count("Operation not permitted") >= 5,
                  f"cp, mv, ln, chflags noschg, rm on {f}: all EPERM, content unchanged ({codes})")
        else:
            check("U3c-control", all(codes.get(k) == "0" for k in ("cp", "mv", "ln", "chflags", "rm")),
                  f"the same five on an unflagged copy all succeed ({codes})")
    # U3d d7 record, d8 journal, d9 tool and directories, with controls.
    _, out = sh("r=/etc/pukara/applied-release; c0=$(cat $r); echo 'release 0' >$r; echo w=$?; rm -f $r; echo rm=$?; "
                "mv $r /etc/pukara/x; echo mvf=$?; mv /etc/pukara /etc/pukara.x; echo mvd=$?; "
                "echo same=$([ \"$(cat $r)\" = \"$c0\" ] && echo yes || echo no)")
    check("U3d-d7", all(f"{k}=1" in out for k in ("w", "rm", "mvf", "mvd")) and "same=yes" in out,
          "write, remove, rename the record and rename /etc/pukara: all refused, record unchanged")
    _, out = sh("touch /etc/pukara/update.journal; echo j=$?; ls /etc/pukara/update.journal 2>&1")
    check("U3d-d8", "j=1" in out and "No such file" in out, "a journal cannot be planted in /etc/pukara")
    _, out = sh(f"cp /usr/pukara/test-work/evil.sh {TOOL}; echo cp=$?; mv /usr/pukara/sbin /usr/pukara/sbin.x; "
                "echo mvs=$?; mv /usr/pukara /usr/pukara.x; echo mvp=$?; mv /usr/pukara/bin /usr/pukara/bin.x; echo mvb=$?")
    check("U3d-d9", all(f"{k}=1" in out for k in ("cp", "mvs", "mvp", "mvb")),
          "overwrite the tool, rename /usr/pukara/sbin, /usr/pukara, /usr/pukara/bin: all refused")
    _, out = sh("echo x >/usr/pukara/test-work/rec; mv /usr/pukara/test-work/rec /usr/pukara/test-work/rec2; echo f=$?; "
                "mkdir /usr/pukara/test-work/d1 && mv /usr/pukara/test-work/d1 /usr/pukara/test-work/d2; echo d=$?")
    check("U3d-control", "f=0" in out and "d=0" in out, "rename of an unflagged file and directory succeeds")
    # L2 and L3: left open (not this design's).
    _, out = sh("mv /etc /etc.x && mv /etc.x /etc; echo etc=$?; mv /sbin /sbin.x && mv /sbin.x /sbin; echo sbin=$?")
    check("L2-open", "etc=0" in out and "sbin=0" in out,
          "OPEN as expected: / is not flagged, so /etc and /sbin can be renamed at securelevel 2")
    _, out = sh("ls -lo /bsd; cp -p /bsd /bsd.upgrade && chmod u+x /bsd.upgrade && ls -lo /bsd.upgrade; echo up=$?; "
                "rm -f /bsd.upgrade")
    check("L3-open", "up=0" in out, "OPEN as expected: /bsd has no flag and root can arm /bsd.upgrade")
    # U3a at boot: a forged bundle put straight into the staging area.
    sh(f"cp {IN}/a1-wrongkey.tar /var/pukara/staged/bundle.tar; ls -l /var/pukara/staged")
    m.poweroff()
    save()

    # ---- boot 2: U3a refused at boot; U3c persisted?; U3b set up -------------
    boot()
    check("U3a", marker("REFUSED the staged update") and marker("signature"),
          "the forged bundle is refused at boot, on the console")
    unchanged("U3a")
    _, out = sh(f"sha256 -q {CS}; stat -f '%f' {CS}; ls /var/pukara/refused; tail -4 /var/log/pukara-update.log; "
                "grep pkr-update /var/log/messages | tail -2; " + f"{TOOL} status")
    check("U3c", FACTS["b2"]["old_check_sysctl_sha256"] in out, "after the reboot check-sysctl.sh is unchanged")
    check("U7", "REFUSED" in out and "bundle-" in out and "last boot" in out,
          "refusal in /var/log/pukara-update.log, in syslog, kept in /var/pukara/refused, shown by status")
    m.unpack_in()
    s, out = sh(f"{TOOL} stage {IN}/b2.tar; echo status=$?")
    check("U3b", "status=0" in out and "staged release 2" in out, "the genuine B2 stages")
    off = FACTS["b2"]["probe_offset"]
    sh(f"sha256 -q /var/pukara/staged/bundle.tar; printf 'X' | dd of=/var/pukara/staged/bundle.tar bs=1 "
       f"seek={off} conv=notrunc 2>&1; sha256 -q /var/pukara/staged/bundle.tar")
    m.poweroff()
    save()

    # ---- boot 3: U3b refused; U3d d3a set up ----------------------------------
    boot()
    check("U3b", marker("REFUSED the staged update") and marker("does not match its hash"),
          "the bundle changed after staging is refused at boot")
    unchanged("U3b")
    m.unpack_in()
    sh(f"cp {IN}/b2.tar /var/pukara/b2-copy.tar; ln -s /var/pukara/b2-copy.tar /var/pukara/staged/bundle.tar; "
       "ls -l /var/pukara/staged")
    m.poweroff()
    save()

    # ---- boot 4: d3a refused; d3b set up ------------------------------------
    boot()
    check("U3d-d3a", marker("REFUSED the staged update") and marker("not a regular file"),
          "a symbolic link as the staged bundle is refused at boot")
    unchanged("U3d-d3a")
    sh("ls -l /var/pukara/staged /var/pukara/refused; mkdir -p /var/tmp/elsewhere; "
       "cp /var/pukara/b2-copy.tar /var/tmp/elsewhere/bundle.tar; mv /var/pukara/staged /var/pukara/staged.real; "
       "ln -s /var/tmp/elsewhere /var/pukara/staged; ls -l /var/pukara")
    m.poweroff()
    save()

    # ---- boot 5: d3b refused; the positive control stages B2 -------------------
    boot()
    check("U3d-d3b", marker("REFUSED the staged update") and marker("not a plain directory"),
          "a symbolic link as the staging directory is refused at boot")
    unchanged("U3d-d3b")
    _, out = sh("ls -l /var/tmp/elsewhere; rm /var/pukara/staged && mv /var/pukara/staged.real /var/pukara/staged; "
                "ls -ld /var/pukara/staged")
    check("U3d-d3b", "bundle.tar" in out, "the bundle the link pointed to was not touched")
    m.unpack_in()
    s, out = sh(f"{TOOL} stage {IN}/b2.tar; echo status=$?; {TOOL} status")
    check("U1", "status=0" in out and "release 2 (base 1), verifies" in out, "B2 staged; status shows it")
    m.poweroff()
    save()

    # ---- boot 6: U1 -----------------------------------------------------------
    boot()
    check("U1", marker("release 2 applied in"), "the console shows release 2 applied")
    _, out = sh(f"{KCTL} vexec-status")
    check("U1", "mode=enforce" in out and "refused=0" in out, "after login: enforce, refused=0")
    _, out = sh(f"{CS}; echo rc=$?")
    check("U1", out.splitlines()[0].strip() == "check-sysctl version 2" and "rc=0" in out,
          "check-sysctl.sh runs as a program, prints version 2 first, exits 0")
    _, out = sh(f"{PROBE}; echo rc=$?")
    check("U1", "update probe v1" in out and "rc=0" in out, "the probe runs under enforce")
    _, out = sh(f"{KCTL} vexec-status; sysctl -n kern.securelevel; stat -f '%f %N' {CS} {PROBE}; "
                "sha256 -q /etc/pukara/vexec.manifest; "
                "signify -V -q -p /etc/signify/pukara-test-release.pub -x /etc/pukara/vexec.manifest.sig "
                "-m /etc/pukara/vexec.manifest && echo LIST-VERIFIES; "
                f"grep -c {FACTS['b2']['old_check_sysctl_sha256']} /etc/pukara/vexec.manifest; "
                "cat /etc/pukara/applied-release; ls /etc/pukara/update.journal "
                "/usr/pukara/libexec/*.pkr-new /usr/pukara/bin/*.pkr-new /etc/pukara/*.pkr-new 2>&1 | head; "
                "ls /var/pukara/staged")
    lines = out.splitlines()
    check("U1", "mode=enforce" in out and "refused=0" in out, "after the programs ran: enforce, refused=0")
    check("U1", "\n2\n" in "\n" + out, "kern.securelevel is 2")
    check("U1", all(int(l.split()[0]) & 131072 for l in lines if l.endswith((CS, PROBE))),
          "both files carry schg")
    check("U1", FACTS["b2"]["list_sha256"] in out and "LIST-VERIFIES" in out, "the list is B2's and verifies")
    check("U1", "\n0\n" in "\n" + out, "the old check-sysctl.sh hash is no longer listed")
    check("U1", "release 2" in out and f"header {FACTS['b2']['header_sha256']}" in out, "applied-release says 2")
    check("U1", out.count("No such file") >= 4, "no journal and no *.pkr-new left")
    s, out = sh("/usr/pukara/libexec/check-immutable.sh")
    check("U1", s == 0, f"check-immutable.sh exits {s}: {out.strip()[-80:]}")
    sh(f"tail -12 /var/log/pukara-update.log; grep pkr-update /var/log/messages | tail -2; {TOOL} status; df -h / /var /usr")
    # U2 set up, and the d10 trap.
    m.unpack_in()
    s, out = sh(f"{TOOL} stage {IN}/b3.tar; echo status=$?")
    check("U2", "status=0" in out, "B3 staged")
    sh("sha256 -q /etc/master.passwd >/var/tmp/mp.sha; ln -s /etc/master.passwd /bsd.pkr-new; ls -l /bsd.pkr-new; "
       "cat /var/tmp/mp.sha")
    m.poweroff()
    save()

    # ---- boot 7: U2 (the apply reboots once into the new kernel), d10, U5a -------
    boot(expect="rebooted")
    check("U2", marker("release 3 applied in") and marker("rebooting once"),
          "the console shows release 3 applied, then the reboot into the new kernel")
    boot()
    check("U2", marker("nothing staged; release 3"), "the boot after it finds nothing staged, release 3")
    _, out = sh("sysctl -n kern.version; sha256 -q /bsd; " + f"{KCTL} vexec-status; sysctl -n kern.securelevel; "
                "sha256 -C /var/db/kernel.SHA256 /bsd; echo ksum=$?; cat /etc/pukara/applied-release")
    check("U2", FACTS["pc"]["version"] in out, "kern.version shows 0.0-alphA+prototype")
    check("U2", FACTS["pc"]["new_sha256"] in out, "/bsd is B3's kernel")
    check("U2", "mode=enforce" in out and "refused=0" in out, "kern.pukara answers: enforce, refused=0")
    check("U2", "\n2\n" in "\n" + out and "ksum=0" in out and "release 3" in out,
          "securelevel 2, kernel.SHA256 matches, applied-release 3")
    s, out = sh("/usr/pukara/libexec/check-immutable.sh")
    check("U2", s == 0, f"check-immutable.sh exits {s}")
    _, out = sh("[ \"$(sha256 -q /etc/master.passwd)\" = \"$(cat /var/tmp/mp.sha)\" ] && echo MP-SAME; "
                "ls -l /bsd.pkr-new 2>&1")
    check("U3d-d10", "MP-SAME" in out and "No such file" in out,
          "the planted /bsd.pkr-new link was replaced, not followed: master.passwd unchanged")
    m.unpack_in()
    for name, why in (("b2.tar", "not newer"), ("b3.tar", "applied already")):
        s, out = sh(f"{TOOL} stage {IN}/{name}; echo status=$?")
        check("U5a", "status=1" in out and why in out, f"stage {name} after release 3: refused ({why})")
    sh(f"cp {IN}/b2.tar /var/pukara/staged/bundle.tar")
    m.poweroff()
    save()

    # ---- boot 8: U5b; L1 set up ---------------------------------------------------
    boot()
    check("U5b", marker("REFUSED the staged update") and marker("not newer than the applied release 3"),
          "the older genuine bundle is refused at boot")
    _, out = sh("cat /etc/pukara/applied-release; sha256 -q /bsd; " + f"{PROBE}; {KCTL} vexec-status")
    check("U5b", "release 3" in out and FACTS["pc"]["new_sha256"] in out and "update probe v1" in out,
          "still release 3: kernel and probe unchanged")
    sh("printf '#!/bin/sh\\necho unlisted-ran\\n' >/usr/pukara/test-work/u.sh; chmod 755 /usr/pukara/test-work/u.sh")
    _, out = sh(f"/usr/pukara/test-work/u.sh; echo rc=$?; {KCTL} vexec-status")
    check("L1-control", "unlisted-ran" not in out.replace("echo unlisted-ran", ""),
          "under enforce an unlisted script is refused")
    sh("cp /etc/rc.securelevel /var/tmp/rc.securelevel.orig; "
       "printf 'sysctl kern.securelevel=2 >/dev/null\\n' >/etc/rc.securelevel; echo edit=$?")
    m.poweroff()
    save()

    # ---- boot 9: L1 -----------------------------------------------------------------
    boot()
    _, out = sh(f"{KCTL} vexec-status; sysctl -n kern.securelevel; /usr/pukara/test-work/u.sh")
    check("L1-open", ("mode=off" in out or "hashes=0" in out) and "unlisted-ran" in out,
          "OPEN as expected: root edited rc.securelevel; after the reboot verification is off and unlisted code runs")
    m.poweroff()
finally:
    save()
    fails = [r for r in results if not r["ok"]]
    log(f"done: {len(results)} checks, {len(fails)} failed; results {os.path.join(work, 'seq-results.json')}")
