# R8 option 2 (keep AF and H as written): results

Trial `r8-as-written`, branch `trial/r8-as-written`. Written 2026-12-04
from the evidence available; nothing here goes beyond what the logs show.

Numbering: this plan and the third audit call this option **option 2**.
The request that started this write-up called it option 1; the plans'
numbering is used here.

## State of the trial

Settling run, 2026-12-06 (trial notes under `build/trials/r8-as-written/notes/runs/`, git-ignored):
- Kernel built with `kbuild scripts/alpha/build-kernel.sh --prototype`; `series.txt` lists 0102 and the build
  log shows `sys/kern/subr_suspend.c` and `sys/dev/acpi/acpi_apm.c` changed (run `kbuild2`, status 0, 434 s).
  Harness fix (this trial only): the earlier attempt failed because `builder.qcow2` does not exist in a trial
  layer; the build now runs with `PUKARA_BUILDER=clean`, which selects the trial's `builder_clean-*` layers.
- Installed into the trial image in single-user mode (run `install`): `/bsd` sha256 `fdfb6d00...e4c1`, equal
  to the build's `bsd.sha256`.
- Positive control (run `l1-ctl-alpha`): the same script on the unchanged alpha kernel, before the install.
- System disk is virtio (the harness default), not AHCI: on the alpha kernel `ZZZ` enters the hibernation code
  and then fails to write an image (`acpi0: hibernate_suspend failed`). That differs from option 1's earlier
  run, where QEMU ended. Either way the alpha kernel tries to hibernate, so the control holds.

## Per test

| Test | Result | Evidence |
|---|---|---|
| L1-B, the image as it is (shared) | **FAIL for AF as the image stands** (baseline recorded) | Option 1's run: alpha kernel, securelevel 2, vexec enforce, `apmd` started, `ZZZ` printed `Hibernating system...` and QEMU ended. So today's image lets root hibernate: AF is not enforced. Resume not tried. |
| L1-K, `ZZZ` refused on option 2's kernel, securelevel 2, root | **PASS** | `notes/runs/chain2.log`: `kern.securelevel=2`; `ZZZ: hibernate: Operation not supported`, `ZZZ-exit=1`, `after-ZZZ alive`, kernel line `pukara: hibernation refused` (also in `/var/log/messages`). Control `l1-ctl-alpha.log`: the same script on the alpha kernel gives `Hibernating system...`, then `acpi0: hibernate_suspend failed`, and `ZZZ-exit=0` (it reached the hibernation code). |
| L3, `zzz` refused on option 2's kernel, securelevel 2, root | **PASS** (refusal); stock S3 control BLOCKED | `chain2.log`: `zzz: suspend: Operation not supported`, `zzz-exit=1`, `after-zzz alive`, `pukara: suspend to memory refused`. On the alpha kernel `zzz` prints `Suspending system...`, exits 0 and does not reach S3: QEMU q35 has no ACPI wakeup device. To see a real S3 entry being refused you need a laptop with working S3. |
| L3, lid or power-button trigger | BLOCKED | `machdep.lidaction=2` and `pwraction=2` are accepted at securelevel 2 (both kernels). QEMU has no lid, and no QMP power-button press was sent. They go through the same `sleep_state()` path, which was not checked in this run. Needs a laptop with a lid switch and an ACPI power button. |
| L2, image encrypted | NOT RUN | No marker search. On option 2's kernel no image is written (L1-K). |
| L4b, in-kernel FAT mount of a non-ESP disk, read-write, securelevel 2 | **FAIL for H** (allowed) | `chain2.log` (run l4-sl2): FAT out disk sd2 mounted read-write, `L4b-exit=0`, `hello` read back. H allows in-kernel msdos only for the ESP. |
| L4f, `dd` to raw and block device, securelevel 2 | **PASS** (refused) | `dd: /dev/rsd2c: Operation not permitted`, `dd: /dev/sd2c: Operation not permitted`. Control at securelevel 0 (l4-sl0): the raw write succeeds (`512 bytes transferred`, `L4f-raw-exit=0`). At securelevel 0 the block write gives `Device busy` because the disk is mounted, so it is not a control. |
| L4c, `disklabel -R`, securelevel 2 | **PASS** (refused) | `disklabel: /dev/rsd2c: Operation not permitted`. At securelevel 0 the open succeeds and the write reaches the driver (`DIOCWDINFO: Input/output error`), so the securelevel is what refuses it. |
| L4a, L4d, L4e (FFS stick, FUSE, `bioctl`) | NOT RUN | Need extra USB test disks, which pkrsession does not attach (it only adds the in and out disks). |
| L6, Wi-Fi firmware | NOT APPLICABLE (BLOCKED anyway) | No Wi-Fi in QEMU; D7 adds no firmware. |
| O1, what a laptop user cannot do | Analysis | From L1-K and L3: no sleep or hibernation of any kind. From L4f/L4c: no raw writes to removable disks at securelevel 2. Not measured on hardware. |
| O2, maintenance path for disks | NOT RUN | The securelevel-0 run shows the path exists (raw writes succeed). Not timed. |
| L5, approved-disk rule | NOT APPLICABLE | As the plan says; L4 is this option's answer, and L4 has not run. |
| L6, Wi-Fi firmware | NOT APPLICABLE (BLOCKED anyway) | No Wi-Fi in QEMU; D7 adds no firmware. |
| O1, what a laptop user cannot do | NOT RUN (analysis only) | By design: no sleep on lid close, no carrying work across power-off, no writes to sticks or backup disks without a maintenance boot. None of it measured. |
| O2, maintenance path for disks | NOT RUN | |

Hardware needed for what QEMU cannot show: a real laptop with ACPI S3 and
S4 and a lid switch, to confirm the refusal on every real trigger (lid,
power button, `zzz`/`ZZZ`, low-battery action in `apmd`).

## Rubric

- **Security.** AF is enforced by the 0102 kernel for `zzz` and `ZZZ` at securelevel 2, with the kernel's own
  log line; the alpha kernel tries to hibernate. Raw and label writes to removable disks are refused at
  securelevel 2. H is not fully met: in-kernel FAT mounts of a non-ESP disk are still allowed.
- **Soundness.** The patch is small and applies cleanly. It refuses at the single choke point that both apmd
  paths reach. Lid and button triggers pass through the same function but were not exercised.
- **Fitness.** Low, as the audit says: no sleep at all on a laptop. Confirmed in behaviour, not measured on
  hardware.

Overall: **AF enforced in QEMU (PASS for L1-K and L3)**; H partly (L4b FAIL). Still BLOCKED: real S3/S4, lid,
power button, NVMe (needs a laptop with ACPI S3, a lid switch and an NVMe system disk); L4a/d/e need extra
USB test disks in the harness.
