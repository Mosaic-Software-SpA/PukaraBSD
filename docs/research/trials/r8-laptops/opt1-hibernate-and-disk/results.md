# R8 option 1 (hibernation, no suspend, signed firmware, one approved disk): results

Trial `r8-hibernate-disk`, branch `trial/r8-hibernate-disk`. Written
2026-12-04 from the evidence in the trial tree; nothing here goes beyond
what the logs show.

Numbering: this plan and the third audit call this option **option 1**
(the as-written plan is option 2). The request that started this write-up
had the numbers the other way round; the plans' numbering is used here.

## State of the trial

- Patches `0102-approved-removable-disk.patch` and
  `0103-no-suspend-to-memory.patch` are committed (WIP, `1b110e8`), **not
  built and not run**. The only kernel build (`notes/kbuild-opt1.log`)
  stopped before compiling:
  `build-kernel.sh: the release source is not verified: run fetch-release.sh source`, exit 1.
  `notes/progress.md` records the cause (the trial harness symlinks
  `upstream/*.sig`, signify's `O_NOFOLLOW` refuses them) and a fix made at
  05:50Z by copying the `.sig` files; no build was run after the fix.
  `upstream/SHA256.lock` is modified and uncommitted in the trial tree.
- One guest ran: `l1-alpha` (alpha image, stock alpha kernel, 1G, system
  disk on q35 AHCI), log `notes/l1-alpha.log`, console
  `build/logs/session-20261203T054151Z-l1-alpha-1.console.log`, overlay
  `build/work/r8/l1-alpha-20261203T054151Z.qcow2` (kept, 37.7 MiB).

## Per test

| Test | Result | Evidence |
|---|---|---|
| L1-B, hibernate on the alpha image | **PARTIAL: hibernation starts; resume NOT RUN** | Console: securelevel 2, vexec `mode=enforce hashes=798 refused=0`; `acpi0: sleep states S3 S4 S5`; root on `sd1a` (softraid CRYPTO on AHCI `sd0`), swap on `sd1b` (2099940 blocks); `apmd` started (pid 21522); marker process pid 21148; `ZZZ` printed `Hibernating system...`, then QEMU ended. The script then failed (`GuestEnded`) and never restarted the guest. Whether a complete image was written is not shown; no `unhibernate`/`Unpacking image` line exists. |
| L1-K, option 1's kernel | NOT RUN | Kernel not built (above). |
| L2, the image on disk is encrypted | NOT RUN | No marker search of the disk and no PC1/PC2 were done. The overlay holding whatever S4 wrote is kept for that search. |
| L3, suspend off at securelevel 2 | NOT RUN | Kernel not built. Side observation from L1-B: `acpi0: wakeup devices` is empty, so per `notes/progress.md` the stock kernel refuses S3 in QEMU silently; the stock control is therefore BLOCKED without an ACPI wakeup device. |
| L4, removable disks at securelevel 2 | NOT RUN | No L4 guest ran. |
| L5, the approved-disk rule | NOT RUN | Kernel not built. |
| L6, signed firmware set | BLOCKED | No Wi-Fi in QEMU. Needs a laptop with a tested Wi-Fi chip whose OpenBSD driver loads firmware (e.g. iwm/iwx class Intel). |
| O1, hibernate/resume timings, stick steps | NOT RUN | Needs L1 resume and L5. Real timings BLOCKED: need a real laptop (AHCI or NVMe SSD) under no TCG. |
| O2, refusal when the image does not fit | NOT RUN | |
| O3, changed kernel falls back to a fresh boot | NOT RUN | |

Hardware needed for what QEMU cannot show: a real laptop with ACPI S3/S4,
a lid switch and battery (lid action, real S4 power-off and resume
through firmware), an NVMe disk (OpenBSD hibernation path differs from
AHCI), and a supported Wi-Fi chip (L6).

## Rubric

- **Security.** Not yet assessable from runtime evidence. The one positive
  finding: on the alpha image, root at securelevel 2 with vexec enforcing
  can start hibernation, so the current image does not enforce decision AF
  (plan 02's hibernation ban) today. The approved-disk patch widens what
  securelevel 2 allows (raw writes to one DUID); its refusal cases are
  untested. Image encryption (L2) is unverified.
- **Soundness.** Patches written, never compiled. Design notes in
  `notes/progress.md` (single choke point in `sleep_state()`, kernel-hash
  fallback on resume, image chunks not erased after resume) are reading of
  the source, not test results. The last point is an open concern for
  L2's threat model.
- **Fitness.** Highest of the two options on paper (a laptop can hibernate
  and write one backup disk), but nothing past "hibernation starts" is
  demonstrated.

Overall: **incomplete**. Next steps: build with the fixed `.sig` copies,
redo L1-B with a restart on the same overlay, search the overlay for the
marker (L2), then L1-K, L3, L4, L5.
