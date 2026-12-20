#!/usr/bin/env python3
"""R9-M driver: boot the trial's image normally and watch the console.

    vmslot python3 boot-watch.py --label NAME [--persist] [--in DIR] [SCRIPT]

Like pkrsession.py (whose Session class it uses), but for a boot that may
never offer a login: it ends the session when init reports that getty keeps
failing ("getty repeating too quickly"), after keeping --after seconds more
of the console, or when --login-timeout runs out. If login: is reached, it
logs in as root and runs SCRIPT as pkrsession.py does (files of DIR in
$PKR_IN). Prints a summary: what was seen on the console, and when.
A session that ends without a login stops QEMU; the file systems are then
unclean, and the next single-user boot (pkrsession.py runs fsck -p) repairs
them. Run with PUKARA_BUILD set (. env.sh), under vmslot."""

import argparse
import os
import re
import sys
import time

sys.path.insert(0, "build/trials/bin")
import pkrsession  # noqa: E402
from pkrsession import bt, guest  # noqa: E402

GETTY = re.compile(rb"getty repeating too quickly")
MARKS = [
    ("reordering", re.compile(rb"reordering:[^\r\n]*")),
    ("pukara", re.compile(rb"pukara: [^\r\n]*")),
    ("vexec-refused", re.compile(rb"vexec: refused[^\r\n]*")),
    ("relink", re.compile(rb"reorder_kernel[^\r\n]*")),
]


def boot_until_kernel(s, vm, started, seen):
    run = s.run
    asked = prompts = 0
    while True:
        index = vm.expect([bt.PASSPHRASE, rb"boot> ", bt.BOOTING, rb"(?i)incorrect passphrase", bt.REFUSED],
                          timeout=run.t(900))
        if index == 0:
            if asked:
                raise guest.GuestError("the boot loader asked for the passphrase twice")
            asked = 1
            vm.send_secret(run.passphrase + "\r")
            seen.append(f"{time.time() - started:.0f}s passphrase asked")
        elif index == 1:
            prompts += 1
            if prompts > 1:
                raise guest.GuestError("the boot loader came back to its prompt")
        elif index == 2:
            seen.append(f"{time.time() - started:.0f}s booting {bt.clean(vm.child.match.group(1))}")
            return
        elif index == 3:
            raise guest.GuestError("the boot loader did not take the passphrase")
        else:
            raise guest.GuestError(f"Secure Boot refused the loader: {bt.clean(vm.child.match.group(1))!r}")


def console_text(vm):
    with open(vm.log_path, "rb") as handle:
        return handle.read()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("script", nargs="?")
    p.add_argument("--in", dest="in_dir")
    p.add_argument("--label", required=True)
    p.add_argument("--persist", action="store_true")
    p.add_argument("--login-timeout", type=float, default=2400)
    p.add_argument("--after", type=float, default=150)
    p.add_argument("--timeout", type=float, default=3600, help="seconds for SCRIPT")
    a = p.parse_args()

    build = os.environ["PUKARA_BUILD"]
    label = re.sub(r"[^A-Za-z0-9_.-]", "-", a.label)
    stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
    extra = []
    if a.script:
        files = {"pkr-script.sh": os.path.abspath(a.script)}
        if a.in_dir:
            for top, dirs, names in os.walk(a.in_dir):
                for n in sorted(names):
                    full = os.path.join(top, n)
                    files["in/" + os.path.relpath(full, a.in_dir)] = full
        disk = os.path.join(build, "work", "session-disks", f"{label}-{stamp}", "in.img")
        guest.tar_to_disk(disk, files, size_mb=16)
        extra.append((disk, "raw", True))

    s = pkrsession.Session(label=label, timeout_scale=1.0, persist=a.persist, extra_disks=extra)
    s._make_overlay()
    vm = s._guest(label)
    s.vm = vm
    seen = []
    started = time.time()
    outcome = "unknown"
    status = 70
    summary_path = os.path.join(build, "logs", f"boot-watch-{label}-{stamp}.txt")
    try:
        vm.start()
        boot_until_kernel(s, vm, started, seen)
        try:
            index = vm.expect([bt.LOGIN, GETTY, bt.DDB, bt.SINGLE_USER, bt.NO_ROOT], timeout=a.login_timeout)
        except guest.GuestEnded as error:
            outcome = f"QEMU ended before login: {error}"
            index = -1
        except guest.GuestError:
            outcome = f"no login prompt within {a.login_timeout:.0f}s"
            index = -2
        t = time.time() - started
        if index == 0:
            seen.append(f"{t:.0f}s login: prompt")
            outcome = "login reached"
            bt.login(s.run, vm)
            s.shell = bt.Shell(s.run, vm)
            if a.script:
                names = pkrsession._disk_names(s)
                in_dev = f"/dev/r{names[1]}c"
                s.sh(f"rm -rf /tmp/pkr-in && mkdir -p /tmp/pkr-in && tar xf {in_dev} -C /tmp/pkr-in")
                status, text = s.sh("PKR_IN=/tmp/pkr-in/in sh /tmp/pkr-in/pkr-script.sh 2>&1", timeout=a.timeout)
                out_path = os.path.join(build, "logs", f"boot-watch-{label}-{stamp}.out")
                with open(out_path, "w") as handle:
                    handle.write(text + f"\n[exit {status}]\n")
                print(text)
                print(f"[exit {status}]  (log: {out_path})")
            else:
                status = 0
            s.poweroff()
        else:
            if index == 1:
                seen.append(f"{t:.0f}s init: getty repeating too quickly")
                outcome = "getty fails: no login possible"
            elif index == 2:
                outcome = "kernel debugger"
            elif index == 3:
                outcome = "dropped to single-user"
            elif index == 4:
                outcome = "no root device"
            seen.append(f"{t:.0f}s {outcome}; keeping {a.after:.0f}s more of the console")
            try:
                vm.expect([rb"\x00NEVER\x00"], timeout=a.after)
            except guest.GuestError:
                pass
            vm.stop()
            status = 1
    except guest.GuestError as error:
        outcome = f"session error: {error}"
        vm.stop()
        status = 70
    text = console_text(vm) if os.path.exists(vm.log_path) else b""
    lines = [f"boot-watch {label} {stamp}", f"console log: {vm.log_path}", f"outcome: {outcome}"] + seen
    for name, pattern in MARKS:
        found = [bt.clean(m.group(0)).strip() for m in pattern.finditer(text)]
        lines.append(f"{name}: {len(found)} lines")
        lines += ["  " + f for f in found[:25]]
    with open(summary_path, "w") as handle:
        handle.write("\n".join(lines) + "\n")
    print("\n".join(lines))
    print(f"(summary: {summary_path})")
    sys.exit(status)


if __name__ == "__main__":
    main()
