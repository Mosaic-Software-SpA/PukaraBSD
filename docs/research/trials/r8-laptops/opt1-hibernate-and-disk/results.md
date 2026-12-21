# R8 option 1 (hibernation, no suspend, signed firmware, one approved disk): results

Trial `r8-hibernate-disk`, branch `trial/r8-hibernate-disk`. Written
2026-12-04 from the evidence in the trial tree; nothing here goes beyond
what the logs show.

Numbering: this plan and the third audit call this option **option 1**
(the as-written plan is option 2). The request that started this write-up
had the numbers the other way round; the plans' numbering is used here.

## State of the trial (updated 2026-12-06)

Runs are under the trial's `notes/runs/NAME.log` (git-ignored working
notes); consoles under the trial's `build/logs/`. Paths below are relative
to `build/trials/r8-hibernate-disk/`.

- Kernel built: `notes/runs/kbuild-opt1e.log` (status 0, 199 s), series
  0001-0003 + 0101 + 0102 + 0103; `strings` finds
  `pukara: suspend to memory refused` in the result. Installed into the
  trial image (single-user, `--persist`): `notes/runs/install-k1.log`,
  `/bsd` SHA256 `12e12742...2f5b`, size 33456781 (alpha: 33456604).
- Harness problems fixed in this trial only: (1) `builder.py` wants
  `build/images/builder.qcow2`, which `mktrial` does not layer; the build
  runs with `PUKARA_BUILDER=clean` (`kbuild-opt1c.log` shows the failure).
  (2) The trial's prototype builder layer was left with a dirty file system
  by the 4 December 22:47 restart and the builder's `fsck` stopped
  (`kbuild-opt1d.log`); the layer was moved to `build/work/` and made again
  over the shared one. (3) `notes/l1.py` died when S4 powered QEMU off
  before the shell answered (`l1-alpha2.log`); it now catches that.
- Guests: system disk on q35 AHCI (OpenBSD hibernates only through
  wd/ahci/nvme/softraid over those), 1G, securelevel 2, vexec enforce.

## Per test

| Test | Result | Evidence |
|---|---|---|
| L1-B, hibernate and resume, alpha kernel | **PASS** | `notes/runs/l1-alpha3.log`: `ZZZ`, QEMU powers off; same disk booted again: `unhibernate detected`, `unhibernating @ block 512 length 32MB`, `Unpacking image`; the old shell answers 60 s after power-on; marker process pid 39548 alive (ELAPSED 02:25, older than the resume); securelevel 2; `mode=enforce`. Consoles `build/logs/session-20261206T023852Z-l1-alpha3-*.console.log`. |
| L1-K, the same on option 1's kernel | **PASS** | `notes/runs/l1-k1.log`: `/bsd` is the new kernel (size 33456781); resume lines as above; pid 44692 alive (ELAPSED 02:56); securelevel 2; `mode=enforce`. |
| L2, the image on disk is encrypted | **PASS** (PC2 replaced, see note) | Whole system disk (all qcow2 layers) converted to raw after S4 power-off: marker 0, halves 0/0 (`l1-alpha3.log:94`, `l1-k1.log:95`). PC1: 129 copies in the QMP memory dump just before `ZZZ` (`l1-alpha3.log:86`, `l1-k1.log:87`). PC2 on a plain-swap builder guest was NOT RUN; a separate reading, recorded with L2-R, shows that the image format carries the marker as literal bytes, so a plaintext image would have been seen. |
| L2-R, after resume | **FAIL** | A confidentiality finding, seen on both kernels (`l1-alpha3.log:161`, `l1-k1.log:162`). It concerns upstream code, so the detail is kept in the maintainer's private upstream note, as the upstream procedure requires, and not in this file. It counts against this option until it is resolved. |
| L3, suspend to memory off at securelevel 2 (option 1's kernel) | **PASS** | `notes/runs/l3-k1.log`: as root, `APM_IOC_SUSPEND` and `APM_IOC_STANDBY` on `/dev/apmctl` give `errno=45 (Operation not supported)`; `zzz` through `apmd` exits 1; `machdep.lidaction=1`, `pwraction=2` then QMP `system_powerdown`: QMP stays `running`, uptime continues; `pukara: suspend to memory refused` logged once per trigger (4 in all). |
| L3 control, stock alpha kernel | done (control) | `notes/runs/l3-alpha2.log`: the same ioctls return 0 (`IOCTL SUSPEND n=2 ok`), `zzz` exits 0, no log line, guest stays `running`: stock asks for S3 and silently does nothing (no ACPI wakeup device in QEMU). A real S3 positive control is BLOCKED (below). |
| L4, removable disks at securelevel 2 | NOT RUN | Packages fetched and locked (`upstream/SHA256.lock`); no guest ran. |
| L5, the approved-disk rule | NOT RUN | Kernel now built and installed; no L5 guest ran. L5i (the image still boots to securelevel 2 with vexec enforcing on the new kernel) is shown by `l1-k1.log` and `l3-k1.log`, no other gate was run. |
| L6, signed firmware set | BLOCKED / NOT RUN | Loading firmware: no Wi-Fi in QEMU. The `fw_update` part (L6a-c) was NOT RUN. |
| O1, timings | partial | Under TCG: `ZZZ` to power-off 24 s (alpha) / 17 s; power-on to old shell 60 s / 53 s; image 32 MB at block 512 for a 1G guest. Real timings BLOCKED (real laptop). |
| O2, image does not fit | NOT RUN | |
| O3, changed kernel falls back | NOT RUN | Needs `/bsd.booted` changed between hibernation and resume, inside the encrypted volume; not built. |

## BLOCKED: hardware each needs

- Real S3 (positive control for L3, and that the refusal holds on real
  firmware): an amd64 laptop whose ACPI firmware offers S3 and a wakeup
  device (`acpi0: wakeup devices` non-empty).
- Lid: a laptop with an ACPI lid switch (`acpibtn` LID), to check that
  closing the lid with `machdep.lidaction=1` is refused and logged.
- NVMe: a laptop with the system disk on NVMe (`nvme(4)`), to run L1/L2
  through the nvme hibernate path (only AHCI was tested).
- Wi-Fi (L6): a laptop with a Wi-Fi chip whose driver loads firmware
  (e.g. Intel iwm/iwx).
- Real S4 timings and power-off/resume through real firmware: any of the
  above laptops.

## Rubric

- **Security.** Hibernation writes only ciphertext to the disk (L2) and
  resumes to the same securelevel and vexec mode (L1). Suspend to memory
  is refused at one choke point for every trigger tried (L3). Open
  concern: test L2-R failed after resume (detail in the private upstream
  note); it has to be resolved before this option is safe against a
  root-level reader. The approved-disk rule (L5) is untested.
- **Soundness.** Both patches compile and the patched kernel boots,
  hibernates and resumes. L3 shows the refusal by its outcome (errno,
  log line, guest state) against a stock control.
- **Fitness.** A laptop can hibernate and resume its session; suspend is
  gone. The backup-disk half (L4, L5) is not yet shown.

Overall: **hibernation half PASS with one security finding (L2-R);
approved-disk half NOT RUN.** Next: L4 and L5 on the installed kernel,
then O2/O3.
