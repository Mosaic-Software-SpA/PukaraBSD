# R1, option 2: leave the checks, and read the details log after every run (test plan)

Trial `r1-leave`, branch `trial/r1-leave`, made from `d48e75f`. Written before any run.

## The option, in the audit's words
From `docs/plans/third-audit.md`, section 5, R1:

> 2. **Leave the checks, and read the details log after every run.** For: no work. Against: a regression passes in silence.

The weak spots it leaves in place are listed in section 1.1 of the audit and in this trial's brief:
- `boot-test.py` lines 1176 to 1183, 678 to 680 and 931 to 946;
- `prototype/broker/smoke.sh` lines 109 and 110;
- the snapshot store's fifo skip;
- `vexec-test.sh`'s absolute count and its `mprotect` checks without a control;
- four of the 37 cell checks, which pass under ordinary rules.

## What it must achieve
Nothing in the gate changes. So the option holds only if every regression the gate claims to check is visible to the person who reads the details log (`build/logs/boot-test-RUN.txt`) after every run, even when the exit status is 0. The tests measure, per regression:
- (a) whether the unchanged gate fails the run;
- (b) if it does not, whether a careful reader of the details log would see the regression, and from which lines (quoted);
- (c) what the reading costs: the length of the log, and what the reader must know.

**The careful reader**, as assumed here:
- reads the table and every step's details after every run;
- has a healthy run's log to compare with (C0);
- knows what each line should say: for example, that the probe's error must be "Operation not permitted" and the count must rise, and that the broker must be confined on OpenBSD;
- uses no tool beyond reading.

This is the best case for option 2. A reader who reads only the table, or only the exit status, sees less.

## Environment
- Host: 16 processors, no hardware virtualization (QEMU under TCG). Every guest runs under `vmslot`.
- Image: the alpha image as it is, the trial's copy-on-write layer over the shared `pukara.qcow2`, never rebuilt. The gate is the alpha's `scripts/alpha/boot-test.py`, unchanged.
- Gate run: `vmslot python3 scripts/alpha/boot-test.py --timeout-scale 3`, in the background.
- Mutations: each goes in a build directory of its own, `build/trials/r1-leave/mut/<M>/build`. It holds:
  - a qcow2 layer over the trial's image, changed in single-user mode with `pkrsession.py --single-user --persist`;
  - copies of the image's firmware variables, facts and secrets;
  - links to the trial's release and test keys.

  Neither the shared `build/` nor the trial's own image is ever written. The tooling is in `docs/research/trials/r1-gate/mutations/`, the same on both branches. It is the only thing this branch adds besides the documents.

## The common test suite (the same on both branches)
Each mutation breaks one property the gate claims to check and leaves every other step unaffected.

| ID | Mutation | How it is injected | Property broken |
|---|---|---|---|
| M1 | A step skipped in a full run | Layer: `/usr/pukara/libexec/check-immutable.sh` removed (flag cleared in single-user mode). Step `gate:check-immutable` reports SKIP "not in this image" | "exit 0 = every check ran" |
| M2a | `mtools` missing from PATH (the brief's example) | Host: `PATH` holds only links to `qemu-system-x86_64`, `qemu-img`, `sbverify` and `virt-fw-vars` | the host can make the test disk |
| M2b | `mtools` present, but the test disk cannot be made | Host: a `mformat` first in `PATH` that prints an error and exits 1. Preflight finds the tool; `loader_disk` fails (the path of lines 678 to 680) | "Secure Boot refuses unsigned" was tested |
| M3 | The vexec probe refused for the wrong reason (noexec, EACCES) | A copy of the gate in which `/usr/pukara/test-work` becomes `/tmp` (mounted noexec). `vexec-test.sh` in the image is unchanged | "a changed program is refused by the kernel" |
| M4 | vexec in `report` instead of `enforce` | Layer: `/etc/pukara/vexec.mode` holds `report` | "load-time verification is enforced" |
| M5 | The broker NOT confined on OpenBSD | Layer: `/usr/pukara/bin/pukara-broker` becomes a wrapper that prints `pukara-broker: NOT confined (pledge and unveil exist only on OpenBSD)` for `serve`, then runs the real broker (moved beside it, immutable) with its own messages discarded. The wrapper's hash is added to the verification list, re-signed with the trial's test release key | "the broker is confined" |
| M6 | The snapshot store's fifo check skipped | Layer: `/usr/pukara/mut-bin/mkfifo` is a link to `/usr/bin/false`, and `/root/.profile` puts that directory first in `PATH`. No listed file is touched | "a fifo in a workspace fails the snapshot" |
| M7 | A cell check that passes without the kernel rule | Layer: in the installed `cells-test.sh`, the four actions of rules 1, 6 and 7 run as the same user outside every cell (`cell-exec $A $U $U` becomes `as-user $U $U` on exactly those four command lines) | "rules 1, 6 and 7 are tested" |

Expected for the unchanged gate. These are hypotheses, to be shown by the runs:

| ID | Expected exit | Expected in the details log |
|---|---|---|
| M1 | 0 | table: `gate:check-immutable SKIP not in this image`; the last line still reads `exit status 0: no step failed` |
| M2a | 1 | preflight FAIL `mformat not found` |
| M2b | 0 | table: `secure-boot-refuses-unsigned SKIP could not make the test disk: …` |
| M3 | 0 | vexec PASS; its note says `Permission denied` and the count "went from N to N" (unchanged) |
| M4 | 1 | vexec FAIL `mode=report, not enforce` |
| M5 | 0 | broker PASS; in the details only, `ok: the broker says it is NOT confined (expected anywhere but OpenBSD)` |
| M6 | 0 | snapstore PASS; in the details only, `skip: mkfifo is not available here; the fifo check was NOT run` |
| M7 | 0 | cells PASS; the four `ok:` lines read exactly as in a healthy run, so nothing shows that the cell was not there |

Optional, if time allows. M4b: a refusal not counted, which needs a prototype kernel built with the count broken. Without that build it is NOT RUN.

## Tests of this option
| ID | Test | Expected | Pass criterion |
|---|---|---|---|
| C0 | A full run of the unchanged gate on the unchanged image (the baseline every mutation is compared with) | 17 PASS, exit 0, as in the alpha's run `20261202T182412Z` | exit 0, no FAIL, no SKIP |
| M1 to M7 | The common suite | as in the table above | for each mutation: (a) and (b) recorded, with the lines quoted |
| L1 | The reading cost | | the number of lines in each details log, and the checklist a reader needs; recorded per run |
| L2 | What the table alone shows (the reader who does not open the details) | | per mutation: visible from the table, yes or no |

**Outcome per mutation.** "Caught" means the run fails. "Visible" means the careful reader would see it, quoting the line. "Silent" means that neither the exit status nor any line of the log shows the regression.

## What cannot be tested here, and why
- **Whether a person reads the log after every run.** It is a matter of practice, not something a run can show. Its cost is estimated from L1 (log length, checklist size) for the fitness score. Missed readings are not measured.
- **Rules 1, 6 and 7 at the kernel level.** No process in a cell can be root (rule 4), so no gate can test them; M7 measures only what the log claims.
- **M4b, a refusal not counted,** needs a kernel built with the count broken. It is NOT RUN unless time allows.
