# R6, option 2 (package lists added by approval, effective at the next boot): results

Trial tree `build/trials/r6-next-boot`, branch `trial/r6-next-boot`, from d48e75f.
Status: **implementation incomplete; no test was run.**

## What exists

- Commit b439ed3 (work in progress): `scripts/alpha/pkglist.py` (the package-list reader shared with option 1),
  `fetch-packages.py` changes, and 31 curated lines in `upstream/SHA256.lock`.
- Missing: the approval step, the staging of a list for the next boot, and the `rc.securelevel` change that
  loads it. `make-release.py` and `rc.securelevel` are unchanged from the base.
- A release exists under `build/release/8.0/amd64`, but it is built from the unchanged base scripts, so it
  does not contain this option.
- `build/logs/` is empty. `notes/` holds only the test plan. No guest was started for this option.

No guest was started for this write-up either: there is no image of this option to boot, and a guest of the base
would test option-free behaviour.

## Per test

| Test | Result | Evidence |
|---|---|---|
| K1 runs from the next boot | NOT RUN | no implementation, no image |
| K2 outside the set refused | NOT RUN | as K1 |
| K3 one byte changed refused | NOT RUN | as K1 |
| K4 immutability precondition | NOT RUN | as K1 |
| K5 root attacker, unrequested interpreter | NOT RUN | as K1 |
| K6 removal and update | NOT RUN | as K1 |
| K7 costs | NOT RUN for this option | (a) list sizes for the same curated set are measured in option 1's trial (508 listed files of 24,030); they apply to the lists this option would stage, but this option's own costs (approval, staging, the reboot) are not measured |
| K8 a list's failure path | NOT RUN | as K1 |
| K9 where hashes come from | (a) shared with option 1: PASS there (same reader, same packages); (b) NOT RUN | option 1's `notes/curated-pkglist.err` |
| C1 class question | NOT RUN | as K1 |
| G1 gate | NOT RUN | as K1 |

## Rubric assessment (from the design only; nothing measured)

- **Security:** by design stronger than option 1 against K5: an unrequested interpreter cannot run until an
  approved list is loaded at a boot, so a root attacker at securelevel 2 cannot add one by running `pkg_add`.
  The approval step and its key are untested, and the claim is unverified.
- **Soundness:** unknown. The staged list and its failure path (K8) are the parts most likely to go wrong, and
  none exists yet.
- **Fitness:** costs a reboot per package change, by design. Not measured.
