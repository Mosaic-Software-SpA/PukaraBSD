#!/usr/bin/env python3
# The builder guest of decision X: an unmodified OpenBSD release installed
# unattended into a disk image, with no network device, that runs one job per
# boot and powers off.
#
#   builder.py install            install the release into build/images/builder.qcow2
#   builder.py job DIR [--out D]  run DIR/job.sh inside the builder; everything
#                                 in DIR is handed over, and whatever the job
#                                 puts in /job/out comes back into D
#
# A job never writes to the installed builder image. It runs on a copy-on-write
# layer over it: a throwaway one by default, so that each job starts from the
# same clean builder, or a named one (--disk NAME) that is kept between jobs,
# for work that is worth keeping (a compiled kernel tree). Jobs on different
# layers can run at the same time. `--extra-disk PATH` attaches one more disk
# (sd3, sd4, ...) that the job may read and write in place.
#
# The install image must already be verified (fetch-release.sh). The sets on
# it carry no signature of their own, so the installer is told to go on
# without one: the image as a whole was checked against the signed list.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import argparse
import os
import secrets
import sys
import time

import guest
from guest import Guest, GuestError, fail

RELEASE_FILE = os.path.join(guest.ROOT, "upstream", "release")


def release():
    values = {}
    with open(RELEASE_FILE) as handle:
        for line in handle:
            line = line.strip()
            if line and not line.startswith("#"):
                key, _, value = line.partition("=")
                values[key] = value
    return values


REL = release()
RELEASE = REL["OPENBSD_RELEASE"]
SHORT = REL["OPENBSD_RELEASE_SHORT"]
ARCH = REL["OPENBSD_ARCH"]

# PUKARA_BUILDER=NAME selects another installed builder (builder_NAME.qcow2),
# so that one can be kept clean while another holds a compiled tree.
BUILDER_NAME = "builder" + ("_" + os.environ["PUKARA_BUILDER"] if os.environ.get("PUKARA_BUILDER") else "")
BUILDER_DISK = os.path.join(guest.IMAGES, BUILDER_NAME + ".qcow2")
INSTALL_IMAGE = os.path.join(guest.BUILD, "upstream", f"install{SHORT}.img")

# One root filesystem: the builder is a workshop, not a model system.
DISKLABEL_TEMPLATE = """\
/\t20G-*\t95%
swap\t1G-2G\t5%
"""

# Runs at the end of every boot of the builder.
RC_LOCAL = """\
# PukaraBSD alpha builder (scripts/alpha/builder.py). If the second disk
# carries a job, run it, write /job/out to the third disk and power off.
if [ -c /dev/rsd1c ] && [ -c /dev/rsd2c ]; then
	rm -rf /job/in /job/out
	mkdir -p /job/in /job/out
	if tar xf /dev/rsd1c -C /job/in 2>/dev/null && [ -f /job/in/job.sh ]; then
		echo "PKR-JOB-START $(date -u +%Y-%m-%dT%H:%M:%SZ)"
		( cd /job/in && sh ./job.sh; echo $? >/job/out/status ) 2>&1 |
		    tee /job/out/job.log
		( cd /job/out && tar cf /dev/rsd2c . )
		echo "PKR-JOB-END status=$(cat /job/out/status) $(date -u +%Y-%m-%dT%H:%M:%SZ)"
		sync
		halt -p
	fi
fi
"""


def response_file(password):
    return f"""\
System hostname = builder
Password for root account = {password}
Start sshd(8) by default = no
Do you expect to run the X Window System = no
Change the default console to com0 = yes
Which speed should com0 use = 115200
Setup a user = no
What timezone are you in = UTC
Which disk is the root disk = sd0
Encrypt the root disk with a (p)assphrase or (k)eydisk = no
Use (W)hole disk MBR, whole disk (G)PT, (O)penBSD area or (E)dit = whole
URL to autopartitioning template for disklabel = file:///tmp/j/disklabel.template
Location of sets = disk
Is the disk partition already mounted = no
Which disk contains the install media = sd1
Which sd1 partition has the install sets = a
Pathname to the sets = {RELEASE}/{ARCH}
Set name(s) = -game* -x*
Directory does not contain SHA256.sig. Continue without verification = yes
"""


def write(path, text, mode=0o644):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as handle:
        handle.write(text)
    os.chmod(path, mode)


def installer_shell(vm, boot_timeout=900):
    """From power-on to a shell in the install ramdisk with a known prompt."""
    vm.boot_prompt_serial()
    vm.expect(r"\(I\)nstall, \(U\)pgrade, \(A\)utoinstall or \(S\)hell\? ", timeout=boot_timeout)
    vm.sendline("s")
    vm.expect(r"# ", timeout=60)
    # Plain line input: the ramdisk shell's editing mode redraws long lines.
    vm.sendline("set +o emacs; PS1='PKR''> '")
    vm.shell_prompt()


def install(args):
    if not os.path.exists(INSTALL_IMAGE):
        fail(f"{INSTALL_IMAGE} is missing: run fetch-release.sh install first")
    if os.path.exists(BUILDER_DISK) and not args.force:
        fail(f"{BUILDER_DISK} exists; --force replaces it")
    if os.path.exists(BUILDER_DISK):
        # Layers made over the old image are worthless over a new one.
        for entry in os.listdir(guest.IMAGES):
            if entry.startswith(BUILDER_NAME + "-") and entry.endswith(".qcow2"):
                os.remove(os.path.join(guest.IMAGES, entry))
        os.remove(BUILDER_DISK)
    work = os.path.join(guest.WORK, BUILDER_NAME + "-install")
    password = secrets.token_urlsafe(18)
    write(os.path.join(work, "install.conf"), response_file(password), 0o600)
    write(os.path.join(work, "disklabel.template"), DISKLABEL_TEMPLATE)
    write(os.path.join(work, "rc.local"), RC_LOCAL)
    # Console password of this throwaway guest; it has no network device.
    write(os.path.join(guest.BUILD, BUILDER_NAME + "-root-password"), password + "\n", 0o600)
    handover = os.path.join(work, "handover.img")
    guest.tar_to_disk(handover, {
        name: os.path.join(work, name)
        for name in ("install.conf", "disklabel.template", "rc.local")
    }, size_mb=8)
    guest.make_disk(BUILDER_DISK, args.size)

    # Two processors, so that the installer picks the multiprocessor kernel
    # for the installed system (with one, the builder would compile on one).

    vm = Guest(BUILDER_NAME + "-install",
               [(BUILDER_DISK, "qcow2", False), (INSTALL_IMAGE, "raw", True),
                (handover, "raw", True)],
               memory="2G", smp=2, boot_disk=1)
    started = time.time()
    vm.start()
    try:
        installer_shell(vm)
        vm.must("cd /dev && sh MAKEDEV sd2 && cd /")
        vm.must("mkdir -p /tmp/j && tar xf /dev/rsd2c -C /tmp/j && chmod 644 /tmp/j/*")
        vm.sendline("install -af /tmp/j/install.conf; echo PKRINSTALL=$?=")
        vm.expect(rb"PKRINSTALL=(\d+)=", timeout=args.timeout)
        status = int(vm.child.match.group(1))
        vm.shell_prompt()
        if status != 0:
            raise GuestError(f"the installer exited {status}; see {vm.log_path}")
        # The new system is still mounted on /mnt. Nothing may reach for the
        # network at first boot: this guest has none.
        vm.must("test -x /mnt/bin/ksh")
        vm.must("cp /tmp/j/rc.local /mnt/etc/rc.local && rm -f /mnt/etc/rc.firsttime")
        vm.must("sync")
        vm.sendline("reboot")
        vm.wait_exit(300)
    except GuestError as error:
        vm.stop()
        fail(str(error))
    vm.stop()
    print(f"builder installed in {int(time.time() - started)} s: {BUILDER_DISK}")


def layer(name):
    """A copy-on-write layer over the builder image. The image under it must
    never change again, so it is made read-only here."""
    import subprocess
    path = os.path.join(guest.IMAGES, f"{BUILDER_NAME}-{name}.qcow2")
    if not os.path.exists(path):
        os.chmod(BUILDER_DISK, 0o444)
        subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "qcow2",
                        "-b", BUILDER_DISK, path], check=True)
    return path


def job(args):
    if not os.path.exists(BUILDER_DISK):
        fail(f"{BUILDER_DISK} is missing: run `builder.py install` first")
    source = os.path.abspath(args.dir)
    if not os.path.isfile(os.path.join(source, "job.sh")):
        fail(f"{source}/job.sh is missing")
    name = args.name or os.path.basename(source.rstrip("/"))
    out_dir = os.path.abspath(args.out or os.path.join(guest.WORK, name + "-out"))
    files = {}
    for entry in sorted(os.listdir(source)):
        path = os.path.join(source, entry)
        if os.path.isfile(path):
            files[entry] = os.path.realpath(path)
    in_disk = os.path.join(guest.WORK, name + "-in.img")
    out_disk = os.path.join(guest.WORK, name + "-out.img")
    guest.tar_to_disk(in_disk, files)
    guest.blank_disk(out_disk, args.out_mb)

    system_disk = layer(args.disk or f"tmp-{name}-{os.getpid()}")
    disks = [(system_disk, "qcow2", False), (in_disk, "raw", True), (out_disk, "raw", False)]
    for extra in args.extra_disk or []:
        path, _, mode = extra.partition(":")
        if not os.path.exists(path):
            fail(f"extra disk {path} is missing")
        disks.append((os.path.abspath(path), "qcow2" if path.endswith(".qcow2") else "raw", mode == "ro"))
    vm = Guest(BUILDER_NAME + "-" + name, disks, memory=args.memory, smp=args.smp)
    started = time.time()
    vm.start()
    try:
        # The installed system already has its console on the serial port.
        vm.expect(r"PKR-JOB-START", timeout=args.boot_timeout)
        vm.expect(rb"PKR-JOB-END status=(\d+)", timeout=args.timeout)
        status = int(vm.child.match.group(1))
        vm.wait_exit(600)
    except GuestError as error:
        vm.stop()
        if not args.disk:
            os.remove(system_disk)
        fail(str(error))
    vm.stop()
    if not args.disk:
        os.remove(system_disk)
    taken = guest.tar_from_disk(out_disk, out_dir)
    os.remove(in_disk)
    os.remove(out_disk)
    print(f"job {name}: status {status} after {int(time.time() - started)} s; "
          f"{len(taken)} files in {out_dir}; console log {vm.log_path}")
    sys.exit(0 if status == 0 else 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0] if __doc__ else None)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("install")
    p.add_argument("--size", default="60G")
    p.add_argument("--force", action="store_true")
    p.add_argument("--timeout", type=int, default=6 * 3600)
    p.set_defaults(func=install)
    p = sub.add_parser("job")
    p.add_argument("dir")
    p.add_argument("--name")
    p.add_argument("--out")
    p.add_argument("--out-mb", type=int, default=256)
    p.add_argument("--memory", default="8G")
    p.add_argument("--smp", type=int, default=None)
    p.add_argument("--timeout", type=int, default=24 * 3600)
    p.add_argument("--boot-timeout", type=int, default=1800,
                   help="seconds to wait for the guest to boot and start the job")
    p.add_argument("--disk", help="name of a layer that is kept between jobs")
    p.add_argument("--extra-disk", action="append", help="PATH or PATH:ro, attached after the job disks")
    p.set_defaults(func=job)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
