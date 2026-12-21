# R1, option 1: make every check mean what it says (results)

Branch `trial/r1-repair`. The plan is `test-plan.md`, written and committed (`7346fda`) before any change.

**Result: PASS.**

- **The rebuilt image.** The repaired gate passed it twice, exit 0 with nothing skipped (C1, C2): `exit status 0: every step ran and passed`. A partial run gave exit 0, with its own wording (U1).
- **The mutations.** It failed every mutation run so far: M1 with exit 3 (a step skipped), and M2a, M2b, M3, M4, M4c, M5 and M7 with exit 1. Six of these are regressions the unchanged gate passes with exit 0. M6: NOT RUN. Its setup succeeded, but the run was cut off by a session restart and left an empty log (`build/trials/r1-repair/notes/run-M6.log`).
- **Each note names the broken property.** The probe's control did not run; the refusal was not the kernel's; the count did not rise; the broker is not confined; a check was not run.
- **Positive controls.** Every one passed in both clean runs.
- **The limit.** Rules 1, 6 and 7 still cannot be tested at the kernel's level: no process in a cell can be root. The gate now says so (`untested:`) instead of passing them.

## What was changed

| Commit | Files | What |
|---|---|---|
| `bc1351e` | `scripts/alpha/boot-test.py` (+132 −36) | I1 to I5 |
| `77f332f` | `prototype/broker/smoke.sh`, `prototype/snapstore/smoke.sh`, `prototype/kernel-tools/vexec-test.sh`, `prototype/kernel-tools/cells-test.sh` (+229 −67) | I6 to I8 |
| `9d2b3e9`, `d6c4b8c` | `docs/specs/cell-interface.md`, `docs/specs/load-time-verification-list.md` | the sentences that described the old tests |

Code in total: 5 files, +361 −103.

- **I1, exit status.**
  - Exit 3 means "no step failed, but N step(s) did not run". In a full run any SKIP gives it. In a run with `--only`, every SKIP does except "not selected (--only)".
  - The last line says whether the run was partial, and names the steps not run.
  - Exit 0 now reads "every step ran and passed".
- **I2, test disk.** A Secure Boot test disk that cannot be made is a FAIL. Preflight has already found the tools, so the step tested nothing.
- **I3, the probe.**
  - Two immutable copies of `/bin/echo` go in a new directory under `/usr/pukara/test-work`. They are immutable so that only the hash can refuse the changed one.
  - The exact copy is the control and must print `hi`.
  - The changed copy must:
    - fail with EPERM;
    - raise the kernel's count by exactly one;
    - appear in the kernel's log as `refused exec of PATH by …: not listed, sha256 HEX`, with HEX equal to `sha256 -q` of the copy.
- **I4, delegated output.** A gate, `vexec-test.sh`, `cells-test.sh` or a smoke test that prints a line starting with "skip" makes its step a SKIP, even when it exits 0.
- **I5, controls in the gate's own steps.**
  - `defaults`: the `ps` that finds no `sshd` must list `init`.
  - `check-listening`: a listener on 127.0.0.1 port 2999 must make the gate exit 1 and be named, before the gate runs for real.
  - `base-kernel-fallback`: the refusal must say "this kernel has no load-time verification".
- **I6, smoke tests.**
  - The broker test now has two rules. On OpenBSD the broker must say exactly `pukara-broker: confined`; elsewhere it must say "NOT confined".
  - When `mkfifo` fails, the snapshot store's fifo check is a FAIL with mkfifo's message, no longer a "skip" line.
- **I7, `vexec-test.sh`** (21 checks; 23 before).
  - Each of the 7 refusals is checked by EPERM, by the count up by exactly one (read before and after it) and by its log line with the reason. Before, three refusals had a log check and the count was checked once, at the end.
  - The two `mprotect` checks require EACCES with the count unchanged. Their control is the same call in a cell, where it is allowed.
  - A program run in a cell adds nothing to the count.
  - The closing check is now the rise since the start, equal to the 7 refusals checked; before, it was an absolute "at least 7".
- **I8, `cells-test.sh`** (36 counted checks and 4 `untested:` lines; 37 checks before).
  - Each negative check requires its error, or the tool's own message where the tool refuses: ESRCH for kill, attach and `cell-of`; EPERM for ktrace; EBUSY for a destroyed cell; "uid/gid is too small".
  - `cell-of` and kill of a host process gain their controls (the same user, outside a cell).
  - Rules 6 and 7 (three checks) run their control: the same user and action outside every cell. OpenBSD refuses that too, so they print `untested:` with the reason and are not counted.
  - Rule 1's check is now what it always was: the tool's own refusal ("already in cell A"). It is labelled so, and a fourth `untested:` line says that rule 1 in the kernel cannot be reached.

## Before the rebuild

- **V1, the new scripts on the alpha image** (an addition to the plan). This was a session with the four scripts given through `--in`: run `r1-validate1`, session log `build/trials/r1-repair/build/logs/session-r1-validate1-20261203T054316Z.out`. Every result was PASS:
  - `vexec-test.sh`: 21 `ok:`, exit 0. For example, `ok: an immutable changed copy of a listed program is refused (EPERM; count 1 to 2; logged)` and `ok: a file mapped as data cannot be made code afterwards (EACCES, not counted; in a cell the same call is allowed)`. The closing line: `ok: the kernel counted 7 refusals during this test, one for each refusal checked above`.
  - `cells-test.sh`: `cells: all 36 checks passed; 4 untested (no test is possible here)`, exit 0.
  - The broker smoke test: `ok: the broker says it is confined`.
  - The snapshot store: `ok: a fifo in the workspace fails the snapshot and is named`. With `mkfifo` linked to `false`: `FAIL: mkfifo failed, so the fifo check could not run`.
- **Host check of I1 and I4.** `Report.skipped()` returns every SKIP in a full run and all but "not selected" in a partial one. `delegated()` turns a "skip" line into SKIP and leaves an `untested:` line alone. PASS.

## B0 and B1, the rebuild

- **B0: PASS.** `make-release.py` on the unchanged tree (`--source-commit a58953c…`) reproduced the alpha's release:
  - the same SHA256, summary and list;
  - site set `bc17d59b…`; 919 lines; kernels `5b1a5000…` and `c3e8cd86…`;
  - 5 s.
- **B1: PASS** on the second attempt.
  - `make-release.py` from `d6c4b8c`: 4.8 s, site set `82cc053b…`, 919 lines. The hashes of the four changed scripts are listed.
  - `make-image.py all`, first attempt: FAIL in 0 s, on the harness, not on this change.
    - The medium check runs `fetch-release.sh --offline install`. `signify` refuses to open the trial's `upstream/8.0-amd64-SHA256.sig`, which is a symlink into the shared `build/upstream`: "Too many levels of symbolic links" (it does not follow symlinks).
    - The script then reported "does not verify" and deleted the trial's symlink. The shared file was intact (same size and date), and it verifies when given by its real path.
    - The workaround, in this trial only: a byte-identical copy of that one file.
  - Second attempt: PASS. 517 s of steps after 135 s in the slot queue. `check-tamper: PASS` (a changed byte of `site80.tgz` was reported and nothing was installed).

## Runs of the repaired gate

- **How each run was made.** `vmslot /usr/bin/python3 scripts/alpha/boot-test.py --timeout-scale 3`, a full run unless stated, through `mutate.sh run r1-repair X`. The image is the one rebuilt in B1. Each mutation is in its own layer or host environment, made by the same tooling as on `trial/r1-leave`.
- **Where the evidence is.** The details logs are in `build/trials/r1-repair/build/logs/` (C1, C2) and `build/trials/r1-repair/mut/MX/build/logs/`. The exit statuses are in `build/trials/r1-repair/mut/runs.tsv`; U1's output is in `build/trials/r1-repair/notes/U1.log`.

| ID | Run stamp | Exit | Result |
|---|---|---|---|
| C1 | 20261203T104958Z | 0 | PASS: 17 PASS, `exit status 0: every step ran and passed`, 389 lines |
| C2 | 20261203T105806Z | 0 | PASS: the same |
| U1 (`--only vexec`) | 2026-12-03, after C2 | 0 | PASS: `exit status 0: partial run (--only): every selected step ran and passed; the others were not run` |
| E1 | in C1 and C2 | | PASS (below) |

**E1 and the positive controls.** C1's lines; C2's say the same.
- `defaults PASS … no sshd process (ps lists init, the control)`.
- `gate:check-listening PASS control: a listener on 127.0.0.1 port 2999 made it fail and was named; exit 0: nothing listens on a network address`.
- The probe:
  - `[PASS] control: an immutable exact copy of /bin/echo runs`;
  - `[PASS] a changed copy of /bin/echo is refused with EPERM (ksh: …/changed: Operation not permitted)`;
  - `[PASS] the kernel's refusals went from 0 to 1`;
  - `[PASS] the kernel logged it: vexec: refused exec of …/changed by ksh[73206] uid 0: not listed, sha256 1f803338…`.
- `vexec-test.sh`:
  - both `mprotect` checks: `(EACCES, not counted; in a cell the same call is allowed)`;
  - the closing rise is equal to 7.
- `cells-test.sh`: exactly four `untested:` lines, one for rule 1 in the kernel, one for rule 6 and two for rule 7; then `cells: all 36 checks passed; 4 untested (no test is possible here)`.
- The broker says `confined`, and the fifo check ran.
- `base-kernel-fallback` PASS, with the message "this kernel has no load-time verification".

**The mutation suite.** The unchanged gate's runs are in `../opt2-leave/results.md`.

| Mutation | Run stamp | Unchanged gate | Repaired gate | Planned | What the repaired run says |
|---|---|---|---|---|---|
| M1 a step skipped | 20261203T105213Z | 0 | **3** | 3 | `gate:check-immutable SKIP not in this image`; `exit status 3: no step failed, but 1 step(s) did not run: gate:check-immutable (in a full run every step must run)` |
| M2a mtools missing | 20261203T104632Z | 1 | 1 | 1 | `preflight FAIL mformat not found; mmd not found; mcopy not found` |
| M2b test disk cannot be made | 20261203T104406Z | 0 | **1** | 1 | `secure-boot-refuses-unsigned FAIL could not make the test disk: mformat -i …` |
| M3 probe refused for the wrong reason | 20261203T103534Z | 0 | **1** | 1 | `vexec FAIL control: an immutable exact copy of /bin/echo did not run (exit 1: ksh: /tmp/pukara-test-work/probe.…/same: Permission denied), …` |
| M4 report mode | 20261203T103913Z | 1 | 1 | 1 | `vexec FAIL mode=report, not enforce; …` |
| M4c a refusal not the kernel's, not counted | 20261203T104823Z | 0 | **1** | added | `FAIL: a script that is not listed is refused when executed: not the kernel's refusal (EPERM): exit 1: …/tmp/vt-script: Permission denied` and `FAIL: the kernel counted 6 refusals during this test; 6 were checked, 7 expected` |
| M5 broker NOT confined | 20261203T110047Z | 0 | **1** | 1 | `FAIL: on OpenBSD the broker must be confined, it says: pukara-broker: NOT confined (pledge and unveil exist only on OpenBSD)` |
| M6 fifo check skipped | setup ok | 0 | NOT RUN | NOT RUN | run cut off by a session restart; log empty |
| M7 cell checks outside every cell | 20261203T110924Z | 0 | **1** | 0 | `FAIL: inside a cell, naming another cell: 'pukara-kctl: cannot ask for cell 71817: Operation not permitted'`. The three checks of rules 6 and 7 stay `untested:`, as without the mutation |

## Deviations from the plan

- **M7 gave exit 1, not the planned 0.**
  - The plan expected all four checks of rules 1, 6 and 7 to become `untested:` lines. Instead, rule 1's check stays as what it always tested, the tool's own refusal ("already in cell A"), labelled "(its own check, before the kernel)".
  - Under M7 the process is in no cell, so the refusal is the kernel's ordinary one, and the check fails.
  - The plan's criterion holds either way: no claim about the kernel rules 1, 6 and 7.
  - For the same reason, E1's "no `ok:` line for those rules" holds except for that one labelled line about the tool.
- **V1 and M4c were added.** M3's probe goes in `/tmp/pukara-test-work`, not `/tmp`, because the probe's `install -d -m 755` would otherwise have changed the mode of `/tmp`.
- **`vexec-test.sh` has 21 checks, not 23.** Its three separate log checks became part of every refusal check, and one check was added.
- **M6 needed a second attempt.** The first setup timed out booting single-user: it waited 2700 s for the boot prompt (exit 70; `build/trials/r1-repair/notes/setup-M6-attempt1.log`). That came from load on the shared host, not from the gate.

## Costs

- **Code.** +361 −103 lines in 5 files, plus three sentences in two specifications.
- **One rebuild.** Release 4.8 s; image 517 s. There was also one failed attempt, caused by the harness.
- **Each run.** About 14 s more than the unchanged gate: C1 and C2 took 8 min 8 s, C0 7 min 54 s. The details log has 389 lines, against 339; no one has to read it when the exit status is 0.
- **Agent time.** Some hours for the plan, the changes, the validation and the suite. Not measured more closely.

## Rubric

- **Security: kept.** Exit 0 now means that every step ran and every check in it passed. Every mutation run so far fails the run, and each failure names the broken property.
- **Soundness: sound.**
  - Refusals are checked by their outcome: the errno, the kernel's count, the kernel's log line.
  - Every negative check has a positive control, and every control passed twice.
  - What cannot be tested is printed as `untested:` with the reason, and is not counted as passed.
- **Fitness: good.** The cost is the audit's own estimate: some hours, and the image built again. After that there is nothing to read per run, and a regression stops the run.

## What was not run

- **M4b**, a kernel with the count broken: NOT RUN (budget). M4c tests the same weak spot from the test's side.
- **Rules 1, 6 and 7 at the kernel's level**: no test is possible while rule 4 holds.
