# R8 (laptops): comparison of the two trials

Option 1 (`trial/r8-hibernate-disk`): hibernation to the encrypted swap,
no suspend, a signed firmware set, one approved disk.
Option 2 (`trial/r8-as-written`): keep AF and H as written (no suspend, no
hibernation, no disk writes at securelevel 2).
Numbering as in the third audit and both test plans. Results:
`opt1-hibernate-and-disk/results.md` (on its own branch) and
`opt2-as-written/results.md`.

## What was shown

| | Option 1 | Option 2 |
|---|---|---|
| Kernel built | No (build stopped: release source not verified) | No (never attempted) |
| Guests run | 1 (L1-B, alpha image) | 0 own; shares option 1's L1-B |
| Tests PASS | 0 | 0 |
| Tests FAIL | 0 | L1-B: the image today hibernates, AF not enforced |
| BLOCKED | L6 (Wi-Fi); L3 stock control | L3 stock control |
| NOT RUN | everything else | everything else |

The one runtime fact, common to both: on the alpha image at securelevel 2
with vexec enforcing, root can run `ZZZ` and the kernel starts hibernating
(`Hibernating system...`, then QEMU ends). Neither resume nor image
encryption was checked.

## Rubric

| | Option 1 | Option 2 |
|---|---|---|
| Security | Weaker on paper (RAM image at rest, one writable disk at securelevel 2); untested | Stronger on paper; untested; today's image does not meet it |
| Soundness | 402-line patch pair, uncompiled | 83-line patch, uncompiled |
| Fitness | Usable laptop on paper | Not a daily laptop (audit) |

## Verdict

**No decision can be made from the evidence: neither option was tested.**
Both trials stop before a kernel was built. The only finding that holds
either way is that the alpha image does not enforce AF, so whichever
option is chosen, today's image is out of line with plan 02 and must get a
kernel change.

To decide, in order: rebuild with the copied `.sig` files; run L1-K and L3
for both kernels; finish option 1's L1-B with a resume and L2's marker
search on the kept overlay; run L4 once (shared); then L5. What QEMU cannot
settle needs a real laptop with S3/S4, a lid, an NVMe disk and a supported
Wi-Fi chip.
