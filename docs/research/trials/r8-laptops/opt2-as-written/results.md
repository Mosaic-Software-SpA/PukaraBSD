# R8 option 2 (keep AF and H as written): results

Trial `r8-as-written`, branch `trial/r8-as-written`. Written 2026-12-04
from the evidence available; nothing here goes beyond what the logs show.

Numbering: this plan and the third audit call this option **option 2**.
The request that started this write-up called it option 1; the plans'
numbering is used here.

## State of the trial

- `patches/prototype/0102-no-suspend-no-hibernate.patch` is committed (WIP,
  `bf99e39`), **not built and not run**.
- This trial has **no runtime evidence of its own**: `build/logs/` is
  empty, there is no `notes/progress.md`, no build log and no guest log.
- Its plan makes L1-B and L2 shared with option 1 ("the hibernation code is
  the same in both kernels"); option 1's trial ran L1-B once
  (`r8-hibernate-disk/notes/l1-alpha.log` and its console log). That run
  is used below as the shared baseline only.
- No new guest was started for this write-up: option 2's kernel is not
  built, so a run could only repeat the shared baseline or L4 on the alpha
  image, for which no harness exists in this trial.

## Per test

| Test | Result | Evidence |
|---|---|---|
| L1-B, the image as it is (shared) | **FAIL for AF as the image stands** (baseline recorded) | Option 1's run: alpha kernel, securelevel 2, vexec enforce, `apmd` started, `ZZZ` printed `Hibernating system...` and QEMU ended. So today's image lets root hibernate: AF is not enforced. Resume not tried. |
| L1-K, refusal on option 2's kernel | NOT RUN | Kernel not built; no `pukara: hibernation refused` line exists anywhere. |
| L2, image encrypted (shared) | NOT RUN | No marker search done (see option 1's results). |
| L3, suspend to memory | NOT RUN | Stock control BLOCKED in QEMU: `acpi0: wakeup devices` is empty in the shared run, so S3 is refused silently by the stock kernel. Needs a real laptop with working S3 (or an emulated ACPI wakeup device). |
| L4, removable disks at securelevel 2 | NOT RUN | No guest. |
| L5, approved-disk rule | NOT APPLICABLE | As the plan says; L4 is this option's answer, and L4 has not run. |
| L6, Wi-Fi firmware | NOT APPLICABLE (BLOCKED anyway) | No Wi-Fi in QEMU; D7 adds no firmware. |
| O1, what a laptop user cannot do | NOT RUN (analysis only) | By design: no sleep on lid close, no carrying work across power-off, no writes to sticks or backup disks without a maintenance boot. None of it measured. |
| O2, maintenance path for disks | NOT RUN | |

Hardware needed for what QEMU cannot show: a real laptop with ACPI S3 and
S4 and a lid switch, to confirm the refusal on every real trigger (lid,
power button, `zzz`/`ZZZ`, low-battery action in `apmd`).

## Rubric

- **Security.** Strongest on paper (no RAM image at rest, no suspend with
  keys in memory, no raw disk writes at securelevel 2). But the only
  runtime fact shows the current image does **not** enforce AF; the patch
  that would is untested.
- **Soundness.** The patch is small (83 lines) and targets the single
  choke point `sleep_state()`/`request_sleep()`; unverified because never
  compiled. AF enforced only in the kernel is sound only if every trigger
  passes that point (to be shown by L1-K and L3).
- **Fitness.** Low, as the audit says: laptops cannot be used as daily
  machines. Not measured.

Overall: **not tested**. Next steps: build the kernel, run L1-K and L3 on
it, and L4 on the alpha image.
