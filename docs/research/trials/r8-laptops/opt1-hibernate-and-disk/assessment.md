# R8 (laptops), option 1 (hibernation, no suspend, one approved disk): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 2 | Image on disk is ciphertext and suspend is refused, but L2-R failed after resume |
| Ease of implementation | 2 | 402 lines of kernel patch; the approved-disk half (L4, L5) never ran |
| Ease of maintenance | 2 | Kernel patch in spec_vnops.c, subr_disk.c, subr_suspend.c and acpi_apm.c |

## How secure the method is
- Hibernate and resume keep securelevel 2 and vexec enforce on the option's kernel (L1-K, `results.md`).
- The image on the raw disk holds no marker; the marker was in memory 129 times (L2, `results.md`).
- Suspend to memory is refused by ioctl, `zzz` and the power button, with a log line; the stock kernel accepts them (L3 and its control, `results.md`).
- L2-R failed after resume; see the private upstream note.
- Not run: L4 (removable disks), L5 (approved-disk rule), L6 (firmware), O2, O3.
- Never run on a real laptop: no real S3, S4, lid, NVMe or Wi-Fi. Only AHCI in QEMU.
- Rated 2: a failure showed in a run (L2-R); the comparison says the option cannot be adopted until it is resolved (`docs/research/trials/r8-laptops/comparison.md`).

## How easy it was to implement
- Size: openbsd-patch +402 -0; image, tools, build 0; docs +289 (trial-metrics). Five commits.
- Fault: `builder.qcow2` missing from a trial layer; built with `PUKARA_BUILDER=clean` (test harness).
- Fault: trial builder layer left dirty by a restart, `fsck` stopped (test harness).
- Fault: `notes/l1.py` died when QEMU powered off at S4 (test).
- Fault: `signify` refuses the trial's linked `.sig` files (test harness).
- No fault in the option's own patches: the kernel built on the first good builder run and booted.
- Still not working or not shown: the approved-disk rule (L4, L5); the signed firmware step (L6).
- One cycle: kernel build 199 s, plus install and test boots (`notes/progress.md`).

## How easy it is to maintain
- Patch to OpenBSD's files: 402 patch lines in two patches (0102, 0103).
- Files: `sys/sys/pukara.h`, `sys/kern/kern_pukara.c`, `sys/kern/spec_vnops.c`, `sys/kern/subr_disk.c`, `sys/kern/subr_suspend.c`, `sys/dev/acpi/acpi_apm.c`.
- `spec_vnops.c` already carries errata 023, so it changes between releases.
- Own code that ships outside the kernel: none.
- Per release: refit both patches and rebuild the kernel.
- Per machine: one approved backup disk to register (by design; not yet run).
- Keys: none added beyond the firmware signature the design calls for (not built).
- Hibernation depends on the stock image format and resume path; a change there would not be caught until L1 and L2 run again.
- Automated test: the trial's L1 and L3 scripts, not yet in the release tests.
- Rated 2: a patch to kernel files that change, including the disk open path.
