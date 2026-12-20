# R1, the boot-test gate: option 1 (repair) against option 2 (leave)

Method: mutation testing. The same regressions, made by the same tooling
(`mutations/`), were injected into each option's image or host environment, and
each gate ran in full under `vmslot`. Details: `opt1-repair/results.md` and
`opt2-leave/results.md`.

## Per mutation: which gate caught it

"Caught" means the run's exit status is not 0. For option 2, the column after
it says how a careful reader of the log would fare (from its results).

| Mutation | Option 2 (unchanged) exit | Option 2: reader | Option 1 (repaired) exit | Caught by |
|---|---|---|---|---|
| none (C0; C1, C2) | 0 | | 0, 0 | neither, correctly |
| M1 a step skipped in a full run | 0 | table, with knowledge | **3** | option 1 only |
| M2a mtools missing | 1 | | 1 | both |
| M2b Secure Boot test disk cannot be made | 0 | table | **1** | option 1 only |
| M3 probe refused for the wrong reason (noexec) | 0 | note, with knowledge | **1** | option 1 only |
| M4 report mode | 1 | | 1 | both |
| M4c a refusal not the kernel's, not counted | 0 | only by comparing a count with a healthy run | **1** | option 1 only |
| M5 broker NOT confined on OpenBSD | 0 | details only | **1** | option 1 only |
| M6 fifo check skipped | 0 | details only | NOT RUN | not known: the run was cut off by a session restart (empty `notes/run-M6.log`) |
| M7 cell checks of rules 1, 6, 7 outside every cell | 0 | **silent** | **1** | option 1 only |

Totals: option 2 caught 2 of 9; option 1 caught all 8 of the 8 that ran (M6 NOT RUN). Neither gate
failed a clean run.

## Verdict

- **Security.** Option 1: exit 0 means every step ran and every check passed;
  every injected regression stops the run and names the broken property.
  Option 2: 7 of 9 regressions pass with exit 0, and M7 leaves no trace at all.
  **Option 1.**
- **Soundness.** Option 1 checks refusals by outcome (errno, the kernel's count,
  the kernel's log line), gives every negative check a positive control, and
  prints what cannot be tested as `untested:` instead of passing it. Option 2's
  checks pass on the wrong cause (M3, M4c, M7). **Option 1.** Limit shared by
  both: rules 1, 6 and 7 cannot be tested at the kernel's level while no
  process in a cell can be root; only option 1 says so.
- **Fitness.** Option 1 cost +361 −103 lines in 5 files, one image rebuild and
  about 14 s more per run; after that nothing has to be read when the exit is
  0. Option 2 costs nothing up front but requires an expert reading of about
  340 lines after every run, and still misses M7. **Option 1.**

**Recommendation: option 1, repair the gate.**

Harness issue found along the way (not either option's fault): `signify`
refuses the trial's symlinked `upstream/8.0-amd64-SHA256.sig`, and
`fetch-release.sh` then deletes the symlink; see `opt1-repair/results.md`, B1.
