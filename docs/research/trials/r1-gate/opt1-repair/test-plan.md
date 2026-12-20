# R1, option 1: make every check mean what it says (test plan)

Trial `r1-repair`, branch `trial/r1-repair`, made from `d48e75f`. Written before the implementation.

## The option, in the audit's words
From `docs/plans/third-audit.md`, section 5, R1:

> 1. **Make every check mean what it says (recommended):**
>    - exit non-zero when a step is skipped, except in an explicit partial run;
>    - make a test disk that cannot be built a failure;
>    - require the kernel's EPERM and a rising refusal count in the vexec probe;
>    - require "confined" on OpenBSD;
>    - give every negative check a positive control.
>
>    For: the gate proves what it claims. Against: some hours of work, and the image built again.

Section 1.1 lists the weak spots this option must close:
- `boot-test.py` lines 1176 to 1183 exit 0 however many steps were skipped;
- lines 678 to 680 turn a Secure Boot test disk that cannot be made into a SKIP;
- lines 937 to 946 pass the vexec probe whenever the changed copy fails to run, and never check the count;
- `prototype/broker/smoke.sh` lines 109 and 110 accept "NOT confined";
- the snapshot store's smoke test passes when it skips its fifo check;
- `vexec-test.sh` checks an absolute count, and its `mprotect` checks have no positive control;
- four of the 37 cell checks would pass under ordinary OpenBSD rules.

## What it must achieve
1. The gate exits 0 only when every check it reports ran and passed. In a full run, any SKIP is a non-zero exit. In a run with `--only`, only a step that was not selected may be skipped.
2. Each weak spot above, injected as a regression (the mutations below), makes the run fail. Where no test of a rule is possible on this kernel, the gate says so plainly and does not count the check as passed.
3. No false failures. On the unchanged image, built again from this branch, the gate passes twice: exit 0, nothing skipped.

## Environment
- Host: 16 processors, no hardware virtualization (QEMU under TCG). Every guest runs under `vmslot`.
- Image: the trial's own release and image, made again from this branch after the changes:
  - `make-release.py`, with the alpha's own inputs: `bsd.mp`, `bsd` and `bsd.rd` from the trial's copy of `build/release/8.0/amd64/`, and the userland in `build/work/userland-out` (read only);
  - then `make-image.py all`.
  - Before any change, the same `make-release.py` command must reproduce the alpha's site set (`bc17d59b…`). That shows the inputs are right, and that every later difference comes from this branch.
- Gate run: `vmslot python3 scripts/alpha/boot-test.py --timeout-scale 3`, in the background.
- Mutations: each goes in a build directory of its own, `build/trials/r1-repair/mut/<M>/build`. It holds:
  - a qcow2 layer over the trial's image, changed in single-user mode with `pkrsession.py --single-user --persist`;
  - copies of the image's firmware variables, facts and secrets;
  - links to the trial's release and test keys.

  Neither the shared `build/` nor the trial's own image is ever written. The tooling is in `docs/research/trials/r1-gate/mutations/`, the same on both branches.

## What will be implemented (after this plan)
- **I1, exit status** (`boot-test.py`). A new status 3 means "no step failed, but a step was skipped". It applies in a full run to any SKIP, and in a run with `--only` to any SKIP other than "not selected". The header and the table's last line say which case applies.
- **I2, test disk** (`boot-test.py`). A Secure Boot test disk that cannot be made is a FAIL.
- **I3, vexec probe** (`boot-test.py`). Two copies of `/bin/echo` go in a new directory under `/usr/pukara/test-work`, both immutable: an exact copy (the control) and a copy with one byte added. The step requires:
  - the control runs and prints `hi`;
  - the changed copy does not run, and the error is "Operation not permitted" (EPERM);
  - the kernel's refusal count rises by exactly 1;
  - the kernel's log has `vexec: refused exec of <changed copy> by … : not listed, sha256 <its SHA-256>`.

  The copy is immutable so that only the hash can refuse it. A copy that can change is refused as "not immutable", even an exact one, so it would not show that a changed program is refused.
- **I4, delegated output** (`boot-test.py`). A gate, `vexec-test.sh`, `cells-test.sh` or a smoke test that prints a line starting with `skip` makes its step a SKIP, not a PASS. With I1, that fails a full run.
- **I5, controls in the gate's own steps** (`boot-test.py`):
  - `defaults`: the `ps` that finds no `sshd` must list `init`;
  - `check-listening`: before the gate runs, a listener on `127.0.0.1` must make it exit 1 and be named;
  - `base-kernel-fallback`: the refusal must be "this kernel has no load-time verification".
- **I6, smoke tests:**
  - `prototype/broker/smoke.sh`: on OpenBSD the broker must say exactly `pukara-broker: confined`, and elsewhere `NOT confined`, the same rule the egress proxy's test already applies;
  - `prototype/snapstore/smoke.sh`: when `mkfifo` fails, the fifo check is a FAIL, not a skip.
- **I7, `vexec-test.sh`:**
  - every refusal checked by its outcome: the error text (EPERM), a count that rises by exactly 1, and the kernel's log line with its reason;
  - the closing count is the rise since the start, equal to the number of counted refusals (7), not an absolute "at least 7";
  - each `mprotect` check requires "Permission denied" (EACCES) with the count unchanged (these refusals are not counted, by the specification), and has a positive control: the same call in a cell, where load-time verification does not apply, is allowed;
  - "the list takes no more entries" requires EPERM.
- **I8, `cells-test.sh`:**
  - every negative check requires the specific refusal: "No such process" (ESRCH) for kill, attach and `cell-of`; EPERM for ktrace; EBUSY for a destroyed cell; the tool's own message where the tool refuses.
  - The `cell-of` check gains its missing control: the same user, outside a cell, can ask.
  - The four checks of rules 1, 6 and 7 run their control too: the same user and command outside every cell. If the control is refused as well, the check shows nothing about the cell rule. It is then printed as `untested:` with the reason ("no process in a cell can be root, rule 4") and is not counted as passed. If the action in the cell succeeds, the check fails.
  - The rule 1 check is relabelled as what it is: the tool's own refusal ("already in cell"), checked by its message.

## The common test suite (the same on both branches)
Each mutation breaks one property the gate claims to check. Every other step must be unaffected, so that the result shows whether the check for that property catches it.

| ID | Mutation | How it is injected | Property broken |
|---|---|---|---|
| M1 | A step skipped in a full run | Layer: `/usr/pukara/libexec/check-immutable.sh` removed (flag cleared in single-user mode). Step `gate:check-immutable` reports SKIP "not in this image" | "exit 0 = every check ran" |
| M2a | `mtools` missing from PATH (the brief's example) | Host: `PATH` holds only links to `qemu-system-x86_64`, `qemu-img`, `sbverify` and `virt-fw-vars` | the host can make the test disk |
| M2b | `mtools` present, but the test disk cannot be made | Host: a `mformat` first in `PATH` that prints an error and exits 1. Preflight finds the tool; `loader_disk` fails (the path of lines 678 to 680) | "Secure Boot refuses unsigned" was tested |
| M3 | The vexec probe refused for the wrong reason (noexec, EACCES) | A copy of the gate in which `/usr/pukara/test-work` becomes `/tmp` (mounted noexec). `vexec-test.sh` in the image is unchanged | "a changed program is refused by the kernel" |
| M4 | vexec in `report` instead of `enforce` | Layer: `/etc/pukara/vexec.mode` holds `report` | "load-time verification is enforced" |
| M5 | The broker NOT confined on OpenBSD | Layer: `/usr/pukara/bin/pukara-broker` becomes a wrapper that prints `pukara-broker: NOT confined (pledge and unveil exist only on OpenBSD)` for `serve`, then runs the real broker (moved beside it, immutable) with its own messages discarded. The wrapper's hash is added to the verification list, re-signed with the trial's test release key, as `make-release.py` signs it | "the broker is confined" |
| M6 | The snapshot store's fifo check skipped | Layer: `/usr/pukara/mut-bin/mkfifo` is a link to `/usr/bin/false`, and `/root/.profile` puts that directory first in `PATH`. No listed file is touched | "a fifo in a workspace fails the snapshot" |
| M7 | A cell check that passes without the kernel rule | Layer: in the installed `cells-test.sh`, the four actions of rules 1, 6 and 7 run as the same user outside every cell (`cell-exec $A $U $U` becomes `as-user $U $U` on exactly those four command lines), where no cell rule can act | "rules 1, 6 and 7 are tested" |

For each mutation and each gate, the result records two things:
- (a) whether the run fails (a non-zero exit);
- (b) whether the gate's output still claims the broken property (a PASS line, or an `ok:` line in the details).

A gate passes a mutation if it fails the run, or if it makes no claim that the mutation falsifies. A run that exits 0 while claiming the property is a silent false pass.

Expected for option 1:

| ID | Expected exit | Why |
|---|---|---|
| M1 | 3 | I1 |
| M2a | 1 | preflight FAIL, as today |
| M2b | 1 | I2 |
| M3 | 1 | I3: the control does not run, EACCES not EPERM, count unchanged, no log line |
| M4 | 1 | mode check, as today |
| M5 | 1 | I6 |
| M6 | 1 | I6 and I4 |
| M7 | 0 | The four checks were already reported as `untested:` without the mutation, and the mutation changes nothing in that. This exit 0 passes the criterion only if the output makes no claim about rules 1, 6 and 7 |

Optional, if time allows. M4b: a refusal not counted, which needs a prototype kernel built with the count broken (`kbuild`). Without that build it is NOT RUN.

## Tests of this option
| ID | Test | Expected | Pass criterion |
|---|---|---|---|
| B0 | `make-release.py` on the unchanged tree, with the inputs above | summary equal to the alpha's: site set `bc17d59b…`, kernels `5b1a5000…` and `c3e8cd86…`, 919 listed files | all four values equal |
| B1 | `make-release.py` and `make-image.py all` from this branch | the image is made; the tamper check passes | exit 0 for both; `pukara-image.txt` written |
| C1, C2 | Full gate runs on the unchanged image of this branch | 17 steps PASS, no SKIP | exit 0, and the table holds no SKIP and no FAIL |
| U1 | Explicit partial run, `--only vexec` | exit 0; the steps not selected are SKIP "not selected (--only)"; the table says it was a partial run | exit 0 and the partial-run wording |
| E1 | In C1 and C2, the evidence of I3, I5, I7 and I8: probe control `hi`; EPERM; count +1; the log line with the copy's SHA-256; `mprotect` allowed in a cell; vexec-test's closing rise equal to 7; exactly four `untested:` lines in cells-test (rules 1, 6, 7) and no `ok:` line for those rules; the broker `confined`; the fifo check ran | each line present | all present in both runs |
| M1 to M7 | The common suite | as in the table above | as stated there |

## Positive controls (each must pass in C1 and C2, or the negative check beside it proves nothing)
- Secure Boot: the signed loader reaches `boot>` (unchanged).
- vexec probe: the immutable exact copy runs (I3).
- vexec-test: the immutable exact copy runs; the held file runs once closed; the unlisted script runs when `sh` reads it; a listed immutable file maps as code; `mprotect` allowed in a cell (new); an unlisted program runs in a cell.
- cells-test: the same user signals, traces and ktraces outside a cell; `cell-of` answers outside a cell (new); a fresh cell can be entered; the unchecked launcher runs a command as user 20007; the set-user-ID copy runs as its owner outside a cell.
- Gates: a listener on `127.0.0.1` makes `check-listening` fail (new); `ps` lists `init` (new).

## What cannot be tested here, and why
- **Rules 1, 6 and 7 at the kernel level.** All three take a root process in a cell, and rule 4 forbids one: the kernel refuses the exec into a cell while any ID is 0. Every write to `kern.pukara` needs user 0 in cell 0. No gate can catch a kernel without these rules until a kernel test hook exists, for example a test-only option that lets host root enter a cell with ID 0. M7 measures only whether the gate claims them.
- **M4b, a refusal not counted,** needs a kernel built with the count broken. It is NOT RUN unless a `kbuild` slot and time allow.
- **Hardware and firmware other than OVMF:** not available here; not part of this decision.
