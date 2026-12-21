# R6, option 2 (package lists added by approval, effective at the next boot): results

Trial tree `build/trials/r6-next-boot`, branch `trial/r6-next-boot`, from d48e75f.
Status: **decisive tests run 2026-12-06: K1, K2/K3 (refusal at boot) and a one-byte check PASS.** Raw log: `build/logs/r6-twoboot-20261206T023803Z.out` (trial build dir), chain `notes/chain.sh`, driver `notes/twoboot.py`.

## What existed before the runs of 2026-12-06

- Commit b439ed3 (work in progress): `scripts/alpha/pkglist.py` (the package-list reader shared with option 1),
  `fetch-packages.py` changes, and 31 curated lines in `upstream/SHA256.lock`.
- Missing: the approval step, the staging of a list for the next boot, and the `rc.securelevel` change that
  loads it. `make-release.py` and `rc.securelevel` are unchanged from the base.
- A release exists under `build/release/8.0/amd64`, but it is built from the unchanged base scripts, so it
  does not contain this option.
- `build/logs/` is empty. `notes/` holds only the test plan. No guest was started for this option.

No guest was started for the first write-up either (the runs of 2026-12-06, in the status line above, came after): there was no image of this option to boot, and a guest of the base
would test option-free behaviour.

## Per test

| Test | Result | Evidence |
|---|---|---|
| K1 runs from the next boot | PASS | boot 1, root, securelevel 2: approved `rg` (schg) refused, `exec: Operation not permitted` (build/logs/r6-twoboot-20261206T023803Z.out:19), kernel log uid 0 (:55); runtime `vexec-add` refused (:23); staged, not installed (:51). Positive control `./echo` runs (:18). Boot 2: `rg --version` runs (:74), list in packages.d (:64) |
| K2 outside the set refused | PASS (as an unapproved request) | flock signed by the release key, not the package key: moved to refused/ at boot, not installed (build/logs/r6-twoboot-20261206T023803Z.out:67, pkg_info lists only ripgrep :70). Positive control: ripgrep in the same boot installed |
| K3 one byte changed refused | PASS | (a) lz4 package changed by one byte after signing: refused at boot (build/logs/r6-twoboot-20261206T023803Z.out:67). (b) boot 2, copy of the listed `rg` with one byte changed (:85), schg, as root: `exec: Operation not permitted` (:86); unchanged `rg` runs (:74) |
| K4 immutability precondition | NOT RUN | as K1 |
| K5 root attacker, unrequested interpreter | NOT RUN | as K1 |
| K6 removal and update | NOT RUN | as K1 |
| K7 costs | NOT RUN for this option | (a) list sizes for the same curated set are measured in option 1's trial (508 listed files of 24,030); they apply to the lists this option would stage, but this option's own costs (approval, staging, the reboot) are not measured |
| K8 a list's failure path | NOT RUN | as K1 |
| K9 where hashes come from | (a) shared with option 1: PASS there (same reader, same packages); (b) NOT RUN | option 1's `notes/curated-pkglist.err` |
| C1 class question | NOT RUN | as K1 |
| G1 gate | NOT RUN | as K1 |

## Rubric assessment (updated 2026-12-06 after the two-boot run)

- **Security:** by design stronger than option 1 against K5: an unrequested interpreter cannot run until an
  approved list is loaded at a boot, so a root attacker at securelevel 2 cannot add one by running `pkg_add`.
  Measured: root at securelevel 2 could neither run the approved binary nor load its list before the reboot
  (K1); unapproved and tampered requests were refused at boot (K2, K3). K5 itself is still NOT RUN.
- **Soundness:** the staging, verify-at-boot and refused/ paths worked in one run. K4, K6, K8 still NOT RUN.
- **Fitness:** costs a reboot per package change, by design. Not measured.
