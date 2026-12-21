# R8 option 2: keep AF and H as written

Test plan, written before the implementation was built or any test ran.
Trial `r8-as-written`, branch `trial/r8-as-written` from `d48e75f`.

## The option, in the audit's words

Third audit, section 5, R8 (decisions AF, D7 and H), option 2:

> **Keep AF and H as written.** Against: laptops cannot be used as daily
> machines.

The decisions it keeps (`docs/plans/README.md`):
- AF: "Tier-1 storage: passphrase disk encryption as shipped, TPM sealing
  later, no suspend or hibernate." Plan 08: "suspend and hibernate are
  disabled, so no key outlives a power state change." Plan 02 gives the
  reason "a search of the hibernate code found no image encryption".
- H: "Foreign filesystems go through fuse(4) with a sandboxed server each;
  in-kernel msdos only for our own EFI system partition."
- D7: "Bluetooth, wireless, USB storage auto-mount, and remote services off
  by default."
- With securelevel 2 (plan 02), raw disk devices are read-only after boot.

## What it must achieve

1. No suspend to memory and no hibernation, by any trigger, at any
   securelevel (AF).
2. Removable disks behave as securelevel 2 leaves them: no raw writes, so
   no FUSE writes, no formatting, no `bioctl` attach (H with securelevel 2).
3. No firmware path for Wi-Fi (D7: wireless off by default; nothing added).

## Implementation under test

- The alpha kernel does not enforce AF (the prototype patch 0101 does not
  touch suspend or hibernation; `option SUSPEND` and `option HIBERNATE` are
  in GENERIC). Option 2's implementation is therefore
  `patches/prototype/0102-no-suspend-no-hibernate.patch`: `sleep_state()` and
  `request_sleep()` refuse `SLEEP_SUSPEND` and `SLEEP_HIBERNATE` with
  EOPNOTSUPP and a log line (`pukara: suspend to memory refused`,
  `pukara: hibernation refused`).
- Nothing for disks or firmware: they stay as the alpha image has them.

## Environment

As option 1's plan: the trial's layer over the alpha image, QEMU 10.0 under
TCG, guests under `vmslot`, the kernel built with `kbuild
scripts/alpha/build-kernel.sh --prototype` and installed in single-user
mode; the system disk on q35's AHCI controller for the hibernation tests
(OpenBSD's hibernation does not write through virtio), test disks as USB
mass storage, files in on a raw tar disk, results on the console and a FAT
out disk.

## Common test suite (the same IDs as option 1)

### L1. Hibernate with `ZZZ` (the alpha image today, then option 2's kernel)
- L1-B (baseline, the image as it is): boot on AHCI with 1G, start
  `apmd`, `ZZZ`. Records whether today's image hibernates (if it does, AF
  is not enforced today) and whether it resumes. This run is shared with
  option 1's L1 and L2 (the hibernation code is the same in both kernels).
- L1-K (option 2's kernel): the same steps. Expected: `ZZZ` fails with
  EOPNOTSUPP, `pukara: hibernation refused` is logged, the guest keeps
  running (uptime continues, QEMU does not end); also `sysctl
  machdep.lidaction=2` is accepted but leads nowhere (no lid in QEMU; the
  path is the same `sleep_state()` call). Pass: refused with the log line,
  positive control L1-B hibernated. Fail: an image is written.

### L2. The hibernation image on disk is encrypted
Not a property of option 2 (no image is written), but the evidence for or
against plan 02's reason, which option 2 keeps. Run once on the alpha image
(L1-B), shared with option 1: marker process, QMP `dump-guest-memory` (PC1),
`ZZZ`, search of the whole system disk image for the marker (expected 0),
PC2 on an unencrypted swap (the builder image). On option 2's kernel: after
the refused `ZZZ` and a power-off, the marker is not on the disk either.

### L3. Suspend to memory
On the alpha kernel (what the image does today) and on option 2's kernel,
as root at securelevel 2: `zzz` with `apmd` running; `machdep.lidaction=1`,
`machdep.pwraction=2` and a QMP power-button press; errno, `dmesg`, QMP
`query-status`, uptime. Expected on option 2's kernel: refused, with the
log line. The stock control (S3 reached) needs an ACPI wakeup device that
QEMU's q35 does not list; BLOCKED if one cannot be added.

### L4. Removable disks at securelevel 2 (this option's whole disk story)
As option 1's L4, on the alpha image as it is (option 2 changes nothing for
disks): FFS mount read-write and write (L4a), in-kernel FAT mount (L4b,
which H forbids for removable media but the image allows), `newfs`, `fdisk`
and `disklabel` (L4c), FUSE exFAT or NTFS (L4d), `bioctl` attach of an
encrypted backup disk (L4e), `dd` to raw and block devices (L4f); errno for
each; positive controls at securelevel 0 in single-user mode.

### L5. The approved-disk rule
Not part of option 2. The L4 refusals are this option's answer for every
L5 case (formatting, FUSE writes and `bioctl` stay refused for all disks).
Recorded as NOT APPLICABLE, with a pointer to L4.

### L6. Wi-Fi firmware
Not part of option 2 (D7 keeps wireless off and nothing adds firmware).
BLOCKED in any case for drivers (no Wi-Fi in QEMU). Recorded as NOT
APPLICABLE.

## Own tests

- O1 (fitness): what a laptop user cannot do under this option (sleep with
  a closed lid, carry work across a power-off, write a stick or a backup
  disk without a maintenance boot), each from the L1 to L4 evidence.
- O2: the maintenance path for removable disks (single-user boot at
  securelevel 0): time and steps to format and fill a backup disk.

## Positive controls

L1-K: L1-B hibernated on the alpha kernel, so the refusal comes from the
new code (and the log line says so). L3: as option 1. L4: every refused
command succeeds at securelevel 0.

## What cannot be tested here

Wi-Fi, real lids and batteries, S3 on real firmware, cold-boot attacks;
TCG timings only.
