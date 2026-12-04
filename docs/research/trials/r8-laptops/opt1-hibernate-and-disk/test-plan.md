# R8 option 1: hibernation, no suspend, a signed firmware set, one approved disk

Test plan, written before the implementation was built or any test ran.
Trial `r8-hibernate-disk`, branch `trial/r8-hibernate-disk` from `d48e75f`.

## The option, in the audit's words

Third audit, section 5, R8 (decisions AF, D7 and H), option 1:

> - hibernation to the encrypted swap allowed;
> - suspend to memory off;
> - a signed firmware set for tested Wi-Fi chips;
> - one approved removable disk writable at securelevel 2.
>
> For: a laptop becomes a daily machine. Against: a narrow kernel change for
> the disk rule.

And the claim it rests on (section 4.1): "Plan 02 forbids hibernation
because 'a search of the hibernate code found no image encryption'. That
search missed `sys/dev/softraid.c`: `sr_hibernate_io` encrypts the image with
the CRYPTO volume's AES-XTS key before writing it. Suspend to memory keeps
the keys in memory and stays a real risk; hibernation does not." Item 13 of
section 3: "A FUSE server writes through the raw device, which securelevel 2
makes read-only ... the backup-disk case is reasoned from the source, not
tried."

## What it must achieve

1. A laptop can hibernate (`ZZZ`, or the lid) and resume, with its disk
   still unlocked only by the passphrase at the loader, and the image that
   reaches the disk encrypted.
2. Suspend to memory cannot happen, by any trigger, at any securelevel.
3. Firmware for Wi-Fi chips is accepted only when signed by the project's
   firmware key.
4. One disk, chosen before the securelevel rises, can be formatted and
   written at securelevel 2 (FUSE, newfs, bioctl); no other disk can, the
   choice cannot change after the level rises, and the system disk stays
   protected.

## Implementation under test

- `patches/prototype/0102-approved-removable-disk.patch`: `kern.pukara.9`
  holds the approved DUID (writable at securelevel 0 only); `spec_open()`
  lets root open that disk's devices for writing at securelevel 2; never the
  root, swap or dump disk, the boot or root DUID, a DUID of zeros or a DUID
  two attached disks share; at securelevel 2 the label ioctls cannot change
  the approved disk's DUID.
- `patches/prototype/0103-no-suspend-to-memory.patch`: `sleep_state()` and
  `request_sleep()` refuse `SLEEP_SUSPEND` (EOPNOTSUPP, log line
  `pukara: suspend to memory refused`). Hibernation code is untouched.
- Site files: the approved DUID set from `/etc/rc.securelevel` before the
  level rises (a base `perl` call to sysctl(2), since `pukara-kctl` has no
  command for the new node and the image has no compiler); `apmd` started;
  `machdep.lidaction=2` (the lid hibernates).
- A firmware set signed with a separate firmware test key, and that key in
  place of OpenBSD's firmware key (L6).

## Environment

- The trial's copy-on-write layer over the alpha image (softraid CRYPTO
  root, Secure Boot with test keys, vexec enforce, securelevel 2), QEMU 10.0
  under TCG on the shared host, guests under `vmslot`, kernels built with
  `kbuild scripts/alpha/build-kernel.sh --prototype` and installed in
  single-user mode.
- OpenBSD's hibernation writes only through wd, ahci, nvme, sdmmc, ufshci or
  softraid over those (`get_hibernate_io_function`), not virtio. The
  hibernation tests therefore attach the system disk to q35's AHCI
  controller (`ide-hd`), with `-global ICH9-LPC.disable_s4=0` (QEMU 10.0
  offers S3 and S4 already: the alpha's own boot log shows `sleep states S3
  S4 S5`). Test disks for L4 and L5 attach as USB mass storage
  (`usb-storage,removable=on` on `qemu-xhci`), the way a stick or a backup
  disk does. Files go in on a raw tar disk (virtio), results come back on
  the console and a FAT out disk.
- Evidence: console logs under the trial's `build/logs/`, QMP replies, and
  host-side searches of disk images, with run stamps.

## Common test suite (the same IDs for option 2)

### L1. Hibernate with `ZZZ` and resume (root on softraid CRYPTO)
Steps: boot with the system disk on AHCI and 1G of memory; record `dmesg`
(sleep states, `root on`, `swap on`), `disklabel` of the volume (swap
size) and `swapctl -l`; start `apmd`; start the marker process (L2);
run `ZZZ`; wait for QEMU to end (S4 powers the guest off); start QEMU again
on the same disk; give the passphrase at the loader; expect `unhibernate
detected`, the kernel's `unhibernating @ block` line and `Unpacking image`;
press Enter at the old shell.
Expected: the same shell answers; the marker process is alive with the
same PID and marker; `kern.securelevel` is 2 and vexec still `enforce`;
uptime continues. Pass: all of these. Fail: no image written, resume
refused or a fresh boot, or a changed securelevel or vexec mode.
Also on option 1's kernel (L1-K): the same after the kernel is installed.

### L2. The hibernation image on disk is encrypted
Steps: before `ZZZ`, a base `perl` process makes a unique 48-byte marker
from `/dev/urandom` and holds 8 MiB of random bytes with the marker written
every 64 KiB (128 copies, spaced past zlib's 32 KiB window and inside
incompressible data, so that zlib stores them as literal bytes); it prints
the marker once on the console. Just before `ZZZ`, QMP
`dump-guest-memory` writes the guest's memory to a host file. After
power-off, the host converts the whole system disk (all qcow2 layers) to
raw and counts the marker, and also its first and second halves.
Positive control 1 (PC1): the marker is in the memory dump (method works).
Positive control 2 (PC2): the same marker process and `ZZZ` on a guest whose
swap is not encrypted (the builder image, plain FFS and swap, attached on
AHCI): the marker is found on its disk, so a plaintext image would be seen.
Expected: 0 copies on the system disk image; PC1 > 0; PC2 > 0.
Pass: as expected with both controls positive. Fail: any copy on the
system disk. If PC2 cannot be built: the test still reports, with PC2
BLOCKED and the reason.
L2-R (residue, own test): after resume, read the volume's swap partition
through the decrypted device as root and count the marker: says whether
the image stays readable through the unlocked volume after resume.

### L3. Suspend to memory is off and cannot be turned on at securelevel 2
Steps: on the alpha kernel (what the image does today) and on option 1's
kernel, as root at securelevel 2: `zzz` with `apmd` running; `sysctl
machdep.lidaction=1` and `machdep.pwraction=2`, then a power-button press
through QMP `system_powerdown`; record the ioctl's errno, `dmesg`, QMP
`query-status` and uptime.
Expected (option 1): every trigger refused, `pukara: suspend to memory
refused` logged for each, the guest never reaches the suspended state.
The positive control (stock suspend reaching S3 in QEMU) needs an ACPI
wakeup device; the alpha log shows none, and OpenBSD refuses S3 without
one. If no wakeup device can be given to the guest, the control is BLOCKED
and the refusal is shown by the log line, which only the new code prints,
and by the synchronous EOPNOTSUPP (the stock ioctl returns 0).

### L4. Removable disks at securelevel 2, as the alpha image is
Run on the alpha image as it is (the baseline both options share). Disks:
one FFS with an OpenBSD label (made at securelevel 0), one FAT made on the
host (no OpenBSD label), one blank, one exFAT (for FUSE), one softraid
CRYPTO backup volume (made at securelevel 0). As root at securelevel 2:
- L4a mount FFS read-write and write a file (expected to work: mounts use
  the kernel's FSCRED);
- L4b mount FAT read-write with the in-kernel msdos (works today; decision
  H says it should not be offered for removable media) and write;
- L4c `newfs`, `fdisk -iy`, `disklabel -w` on the blank disk and `newfs` on
  the FFS disk (expected EPERM);
- L4d a FUSE file system that writes through the raw device: exFAT or NTFS
  through fuse(4), package fetched with `scripts/alpha/fetch-packages.py`,
  installed at securelevel 0 (expected: cannot run on the host under vexec
  unless listed; listed, it can mount read-only at best; writes refused);
- L4e attach the encrypted backup disk with `bioctl -c C -l` (expected
  EPERM: softraid opens the chunk with NOCRED);
- L4f `dd` to the raw and block device of each disk (the bare rule).
Each refusal recorded with its errno; each with a positive control at
securelevel 0 in single-user mode (the same command succeeding).

### L5. The approved-disk rule (option 1's kernel)
The approved disk: the USB FFS disk (its DUID set in `rc.securelevel`).
- L5a the approved disk can be formatted (`newfs`) and written (`dd`,
  FUSE, files through a mount) at securelevel 2;
- L5b another USB disk, and the FAT stick, cannot (EPERM);
- L5c the approval cannot be changed after the securelevel rises: writing
  `kern.pukara.9` at securelevel 2 gives EPERM and the value stays;
- L5d the system disk stays protected: approving the root volume's DUID or
  the boot chunk's DUID at securelevel 0 is refused (EBUSY); `dd` to the
  system chunk, the volume and the swap partition at securelevel 2 gives
  EPERM while another disk is approved;
- L5e attack: a second disk carrying the same DUID (a copy of the approved
  disk): neither is writable;
- L5f attack: `disklabel` on the approved disk giving it a new DUID is
  refused (EPERM); a raw write over the label sector is tried and recorded
  as the documented limit;
- L5g a DUID of zeros (a stick with no OpenBSD label) cannot be approved in
  effect: nothing becomes writable;
- L5h the encrypted backup disk: with its chunk approved, `bioctl -c C -l`
  attaches it at securelevel 2 and its file system can be mounted and
  written;
- L5i the system's own gates still pass (boot test steps that the image
  runs: `check-*` gates and vexec), so the patch broke nothing obvious.

### L6. A signed firmware set
QEMU has no Wi-Fi device, so loading firmware into a driver is BLOCKED.
Tested instead: `fw_update` on a local firmware directory whose `SHA256` is
signed with the trial's own firmware test key, with that key installed as
the firmware key (`DESTDIR` root, then the real path):
- L6a signed set: accepted and installed;
- L6b unsigned set (no `SHA256.sig`), a set signed by another key, and a
  package whose hash is not in `SHA256`: refused;
- L6c at securelevel 2: whether an installed firmware file can be replaced
  by root afterwards (the kernel reads firmware without any check).
What remains for real hardware is listed in the results.

## Own tests

- O1 (fitness): time to hibernate and to resume, swap size needed, and the
  steps a person takes for a new stick (label, approval, reboot).
- O2: hibernation refused cleanly when the swap is too small or the image
  does not fit (record what the kernel says).
- O3: a resume with a changed kernel falls back to a fresh boot (the kernel
  hash check), fail closed.

## Positive controls (summary)

L1: the boot and the shell before `ZZZ`. L2: PC1 and PC2. L3: the stock
kernel's behaviour, and the log line only the new code prints. L4: every
refused command succeeds at securelevel 0. L5: the approved disk's success
is the control for the other disks' refusals, and the alpha kernel's
refusal of the approved disk is the control for the rule itself.

## What cannot be tested here

- Wi-Fi drivers and firmware loading (no Wi-Fi in QEMU): BLOCKED.
- Real laptop lids, batteries, S3 on real firmware, NVMe and real AHCI
  timings; hibernation on a disk over 512 GiB.
- Cold-boot and DMA attacks against a sleeping or hibernating machine.
- Performance under hardware virtualization (TCG only here).
