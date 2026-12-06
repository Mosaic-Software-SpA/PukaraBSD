# R4 (update path): comparison of the three options

Written by the orchestrator after the settling runs of 6 December 2026. Each option ran on its own rebuilt image.
The evidence is in each option's `results.md`; every result used here was checked against the raw guest output
that the results file names.

| | Opt. 1: staged, applied at boot | Opt. 2: two system partitions | Opt. 3: flags on a subset |
|---|---|---|---|
| Baseline: enforce at securelevel 2, immutable check clean | PASS | PASS (A1) | PASS, after two bugs in the trial's own code were fixed |
| A root attacker at run time plants or alters an update | **PASS.** Refused at the next boot: a wrong-key bundle copied straight into the staging directory (U3d), a genuine bundle altered after staging (U3b), and link redirects (d1–d9, d11, d12). d10 NOT RUN (driver fault) | **PASS for the case run.** Root wrote the inactive system (kernel, a script, even the immutable flag), but the early-boot check against the signed description refused the switch, and a genuine update still worked afterwards (U3a). The label-write step was invalid (wrong disk name); the hand-written request and U3c were NOT RUN | **FAIL (U3).** Root remounts `/usr/pukara` read-write and replaces a site script. Running it directly is refused, but `sh script` runs it as root, the replaced check script reports success, and the change survives a reboot |
| Replay or downgrade | PASS (U5) | PASS (U5) | **FAIL (U5b):** root points the site back at release 0, and the next boot enforces release 0's list |
| Wrong key, tampered bundle | PASS (U3a, U7) | PASS (U7) | not reached |
| A genuine update, kernel included | PASS (U1, U2) | PASS (U1, U2) | not reached |
| Power cut during the update | **PASS for K1–K7:** every cut ends at one whole release. K8 and the write-cache case NOT RUN | **FAIL (U4):** a cut during staging leaves the inactive `/usr` needing a manual `fsck`; later updates are refused until someone does it in single-user mode. The old release keeps booting | BLOCKED (U4): the update tool was refused in the guest, cause not yet known |
| A release that fails its first boot | Not tested. There is no second system to fall back to | **PASS (A2):** switches back to the old release by itself | not tested |
| The boot path on the alpha (`rc.securelevel` and `/` not flagged, `/bsd` not verified) | Left open (L1–L3, as the plan expected): root edits `rc.securelevel` and unlisted code runs after the reboot | Left open (T0) | Its subset flags the boot chain: those writes were refused |
| Cost | Applied at boot in about 4 s; a kernel update takes two boots | Two reboots; staging 78–96 s; the checking boot 141–149 s against 51 s; a second system of 10.2 GB | not measured |

## Verdict

**Option 1, staged updates.**

- **Security.** Options 1 and 2 both stop the decisive attack: nothing unsigned, altered or replayed was applied or
  booted. Option 1 was tried against more variants. Option 3 fails: its unflagged files can be replaced by root at
  run time and rolled back.
- **Soundness.** Option 1 passes the power-cut series where option 2 fails it. Option 1 needed two tool fixes before
  genuine bundles applied; both faults failed safe.
- **Fitness.** Option 1 is the cheapest for one maintainer: one boot for most updates, seconds to apply, no second
  system on the disk.

What option 1 gives up is option 2's automatic switch back to the old release when a new one fails its first boot.

**A condition, whichever option is chosen.** On the alpha the boot path itself is open (L1–L3), so a root attacker
can skip any update path. The R11 items bsd-flags, fail-closed and loader-verifies-kernel close it.

## Still open

- Option 1: d10 and K8 (driver faults), the write-cache case, a timing series, and what happens when an applied
  release does not boot.
- Option 2: the hand-written request, U3c, the label write with the right disk name, and U4's later cuts.
- Option 3: why the update tool was refused at U4. This does not change its verdict.
