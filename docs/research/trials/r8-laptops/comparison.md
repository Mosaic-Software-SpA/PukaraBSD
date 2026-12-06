# R8 (laptops): comparison of the two options

Written by the orchestrator after the settling runs of 6 December 2026. Both options ran on their own kernels, in
QEMU. The evidence is in each option's `results.md`; every result used here was checked against the raw guest
output that the results file names.

| | Opt. 1: hibernation allowed, suspend refused, one approved disk | Opt. 2: the plan as written (no suspend, no hibernation) |
|---|---|---|
| Suspend to memory | Refused through the ioctl, `zzz` and the power button, with a log line each (L3). The stock kernel allows it | Refused (`zzz`), logged, and the machine keeps running |
| Hibernation | Works: `ZZZ` at securelevel 2, and the same disk resumes the old session at securelevel 2 with vexec enforcing (L1) | Refused, logged, and the machine keeps running (L1-K). Control: the alpha kernel enters the hibernation code |
| The image on disk | Encrypted: a marker found 129 times in memory is not on the raw disk (L2) | None is written |
| After resume | **FAIL (L2-R).** A confidentiality finding; the detail is in the maintainer's private upstream note | not applicable |
| Disks | NOT RUN (L4, L5) | Raw and block `dd` and `disklabel` to a removable disk are refused at securelevel 2 (L4f, L4c). The `dd` control at securelevel 0 succeeds; the `disklabel` control failed with an I/O error, so that control is weak. **FAIL for rule H (L4b):** a FAT disk that is not the EFI partition mounts read-write. FFS stick, FUSE and `bioctl` NOT RUN |
| Needs real hardware (BLOCKED) | Real S3 and S4, the lid, NVMe, Wi-Fi with firmware | Real S3 and S4, the lid and power button, NVMe |

## Verdict

**Option 2, the plan as written, for now.**

- **Security.** Option 2 is enforced by its kernel and leaves nothing behind. Option 1 writes only ciphertext and
  resumes correctly, but it fails L2-R, so it cannot be adopted until that is resolved.
- **Soundness.** Both do what they say in QEMU. Neither has run on a real laptop.
- **Fitness.** Option 1 would suit laptops better, because the session survives a closed lid. That is the reason
  to come back to it once L2-R is resolved and its disk half has run.

**Whichever option is chosen:** today's alpha image does not refuse hibernation or suspend, so the refusal patch
is needed now; and a FAT disk that is not the EFI partition mounts read-write (L4b).

## Still open

- Option 1: L2-R, the disk checks (L4, L5), the firmware update.
- Option 2: the FFS stick, FUSE and `bioctl` checks, a clean control for `disklabel`.
- Both: a real laptop.
