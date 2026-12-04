# R6, how packages reach a cell: comparison of the two options

Results: `opt1-prelisted/results.md` (branch `trial/r6-prelisted`) and `opt2-next-boot/results.md`
(branch `trial/r6-next-boot`).

## What the evidence covers

| | Option 1, pre-listed | Option 2, next boot |
|---|---|---|
| Implementation | in place (WIP commit 21ab132) | partial: shared reader only (b439ed3) |
| Release built with the option | yes, `make-release.py: ok` (twice; site sets differ) | no |
| Image | first build failed before any guest; one rebuild was running at writing | none |
| Guest tests K1–K8, C1, G1 | NOT RUN | NOT RUN |
| K9a hash source (host) | PASS, 36 packages | shared reader, same result |
| List size (K7a) | 508 listed of 24,030 files | same lists would apply |

Neither option has a single guest result. The comparison below is therefore of designs plus host-side facts.

## Verdict

**No decision on the evidence; the trial is incomplete.** Provisional leaning, from the design alone:
**option 2**, because option 1 by construction lets root at securelevel 2 install and run any of 508 files,
among them full interpreters (K5), with no reboot, which is what a business OS's lock-down is meant to prevent;
option 2 puts an approval and a boot between `pkg_add` and execution. Option 1's advantage (no reboot) is real
but is a fitness gain bought with the main security property.

This leaning must not be recorded as a decision until:
1. option 1's image builds and K1–K5, K8 and G1 run;
2. option 2's approval, staging and `rc.securelevel` path are written and the same tests run;
3. the differing site sets of option 1's two release runs are explained.
