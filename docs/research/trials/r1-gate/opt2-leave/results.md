# R1, option 2: leave the checks, and read the details log after every run (results)

Branch `trial/r1-leave`. The gate is unchanged: `scripts/alpha/boot-test.py` and the tests installed in the image are as at `d48e75f`. This branch adds only the test plan, the mutation tooling (`../mutations/`) and this file. The plan is `test-plan.md`, written before any run.

## Result in one paragraph

The unchanged gate failed 2 of the 9 mutations: M2a (mtools missing) and M4 (report mode). It exited 0 on the other 7, each a regression of a property it claims to check. A careful reader, as the plan defines one, would see 6 of those 7, and only because they know what each line should say: 2 from a SKIP in the table, 1 from the wording of a note, 2 from the details log only, and 1 only by comparing a number with a healthy run. The seventh, M7, is **silent**: its log is line for line the healthy run's. So option 2 does not meet its own condition, which is that every regression the gate claims to check be visible to the person who reads the log. **Result: FAIL**, on M7 alone, and on cost for the rest (see L1).

## Environment

- The image is the trial's copy of the alpha image. The release is unchanged (B0 on `trial/r1-repair` showed that a rebuild from `d48e75f` reproduces it byte for byte).
- Each mutation runs in its own build directory `build/trials/r1-leave/mut/MX/`. Guest changes are made in a qcow2 layer over the trial image, in single-user mode with `pkrsession.py --persist`. Host changes are a `PATH` (M2a, M2b) or a copy of the gate (M3). The shared image and the shared `build/` were never written.
- Every run: `vmslot /usr/bin/python3 scripts/alpha/boot-test.py --timeout-scale 3` (a full run), through `mutate.sh run r1-leave MX`. The details logs are `build/trials/r1-leave/mut/MX/build/logs/boot-test-STAMP.txt`; C0's is `build/trials/r1-leave/build/logs/boot-test-20261203T034707Z.txt`. The exit statuses are in `build/trials/r1-leave/mut/runs.tsv`.

## Runs

| ID | Run stamp | Exit | Details lines | Gate fails the run? |
|---|---|---|---|---|
| C0 (no mutation) | 20261203T034707Z | 0 | 339 | no: 17 PASS, as in the alpha's run (PASS) |
| M1 a step skipped in a full run | 20261203T053315Z | 0 | 334 | **no** |
| M2a mtools missing from `PATH` | 20261203T061011Z | 1 | 32 | yes |
| M2b the Secure Boot test disk cannot be made | 20261203T061011Z (M2b) | 0 | 338 | **no** |
| M3 the probe refused for the wrong reason | 20261203T061206Z | 0 | 339 | **no** |
| M4 report mode | 20261203T053317Z | 1 | 318 | yes |
| M4c a refusal in `vexec-test.sh` not the kernel's, so not counted | 20261203T060912Z | 0 | 340 | **no** |
| M5 the broker NOT confined on OpenBSD | 20261203T054421Z | 0 | 340 | **no** |
| M6 the fifo check skipped | 20261203T055213Z | 0 | 340 | **no** |
| M7 the cell checks of rules 1, 6, 7 run outside every cell | 20261203T060054Z | 0 | 340 | **no** |

Every exit status is the one the plan predicted.

## Per mutation: what the careful reader would see

"Caught": the run fails. "Visible": the careful reader would see it, from the line quoted. "Silent": neither the exit status nor any line shows it. L2 is the reader who reads only the table.

- **M1. Not caught; visible in the table, given knowledge.**
  - The table shows `gate:check-immutable          SKIP    not in this image`, and the last line still reads `exit status 0: no step failed`.
  - "Not in this image" is the gate's own allowance for a gate newer than the image (`NEW_GATES = ("check-immutable",)`). So the reader must know that this image carries the gate; C0 shows it as PASS.
  - L2: yes.
- **M2a. Caught.** `preflight FAIL mformat not found; mmd not found; mcopy not found`; `exit status 1: a step failed`.
- **M2b. Not caught; visible in the table.**
  - The table shows `secure-boot-refuses-unsigned  SKIP    could not make the test disk: mformat -i …`, while `exit status 0: no step failed`.
  - The claim "Secure Boot refuses an unsigned loader" was not tested, and the run passed.
  - L2: yes.
- **M3. Not caught; visible only with knowledge.**
  - The vexec row reads PASS. Its note says `a changed copy of /bin/echo did not run (exit 1: ksh: /tmp/pukara-test-work/x.30030: Permission denied); the kernel's refusals went from 0 to 0`.
  - C0's says `(exit 1: ksh: /usr/pukara/test-work/x.95645: Operation not permitted); the kernel's refusals went from 0 to 1`.
  - The reader must know that the kernel's refusal is EPERM and that the count must rise. "Permission denied" (EACCES) is noexec refusing before the kernel is asked.
  - L2: the note is on the table row, so the same knowledge is needed.
- **M4. Caught.** `vexec FAIL mode=report, not enforce; a changed copy of /bin/echo ran (exit 0); vexec-test.sh exit 1`.
- **M4c. Not caught; visible only by comparison with a healthy run.**
  - Line 185 reads `ok: a script that is not listed is refused when executed`, as in C0 (line 184).
  - The only trace is line 195, `ok: the kernel counted 7 refusals`, where C0 has `ok: the kernel counted 8 refusals`. The check is "at least 7", and the boot test's own probe supplies one of the 7.
  - To see it, the reader must know that the probe contributes one and that the right number is exactly 8.
  - L2: no.
- **M5. Not caught; visible in the details only.**
  - The table shows `prototype:broker              PASS    exit 0: all checks passed`.
  - Details line 250: `ok: the broker says it is NOT confined (expected anywhere but OpenBSD)`, printed on OpenBSD and marked "ok".
  - L2: no.
- **M6. Not caught; visible in the details only.**
  - The table shows `prototype:snapstore           PASS    exit 0: pukara-snap smoke test: all checks passed`.
  - Details line 311: `skip: mkfifo is not available here; the fifo check was NOT run`.
  - L2: no.
- **M7. Not caught; silent.**
  - The table shows `cells                         PASS    exit 0: cells: all checks passed`.
  - With every number masked (cell numbers and PIDs change per run), the 37 `ok:` lines of cells-test are identical to C0's: `diff` finds no difference.
  - Nothing in the run shows that the four checks of rules 1, 6 and 7 ran outside every cell, where no cell rule can act.
  - L2: no.

Totals: caught 2 of 9; visible from the table 2 (M1, M2b) and 1 more given the knowledge (M3); details only 2 (M5, M6); by comparison of a number with a healthy run 1 (M4c); silent 1 (M7).

## L1: what the reading costs

- **Length.** A full run's details log is 318 to 340 lines (32 when preflight fails), every run.
- **The checklist.** To see the six visible regressions above, the reader must at least:
  1. find no SKIP in a full run, including the one the gate excuses as "not in this image";
  2. find the probe's error to be "Operation not permitted", not "Permission denied";
  3. find the probe's count rising by one;
  4. find vexec-test's closing count equal to exactly 8, not merely at least 7;
  5. find the broker "confined", even on a line that starts with "ok:";
  6. find no "skip" line inside a PASS step.

  Every item needs knowledge of the system that the log does not carry, and items 3 and 4 need a healthy run's log beside it.
- **The limit.** No reading finds M7.

## Deviations from the plan

- **M3.** The copy of the gate puts the probe in `/tmp/pukara-test-work`, a new directory on the noexec `/tmp`, not in `/tmp` itself. The probe's `install -d -m 755` would otherwise have changed the mode of `/tmp`. Commit `57ab432`.
- **M4c added** (commit `4ff0b36`). M4 fails both gates at the check of the mode, so it does not test the absolute count. M4c tests it without a kernel build. The kernel variant in the plan (M4b, a kernel with the count broken) was NOT RUN.
- **M6 setup.** The setup's guest session ended with exit 0 and "M6: mkfifo fails, as wanted", and `mutate.sh` printed "ready". Its own exit status was then 2: I had edited `mutate.sh` (adding M4c) while that bash process was still reading it, so it hit a parse error after "ready". Harmless to the layer; the run that followed shows the mutation in effect (line 311).

## What was not run

- **M4b**, a kernel with the count broken: NOT RUN (M4c is the substitute).
- **Whether a person reads every log**: not measurable, as the plan says. L1 gives the cost.
