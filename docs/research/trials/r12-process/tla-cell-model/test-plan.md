# R12: a TLA+ model of the cell rules, taken from the prototype as it stands

Test plan, written before the model, on branch `trial/pol2-r12-tla` (from `d48e75f`). Trial track `pol2`.

## The item, in the audit's words
Third audit, section 5:
> **R12. Process.**
> - Specifications before code from now on.
> - A TLA+ model of the cell rules, taken from the prototype as it stands (BT).
> - A review by an agent that took no part before a prototype is promoted (AZ).
> - The boot test stays the gate for every change.

Decision BT: "Models are written in TLA+ first ... TLA+ comes first, for the cell rules". The cell interface draft (`docs/specs/cell-interface.md`, "Invariants for the model"): "The model should find the known limits below: the cap passed by concurrent forks and by Exec into a cell, Kill refused once `dying` is full, and a tracer that keeps its control after entering a cell. A model in which the prototype keeps every invariant is wrong."

Only the second item is built here. The other three are process; the results answer them in one paragraph about this session.

## What it must achieve
A model a person can read, written from the prototype as committed (patch `0101`, functions `cell_visible`, `cell_fork_allowed`, `cell_fork_child`, `cell_after_exec`, `cell_exec_allowed`, `cell_exec_commit`, `cell_kill`, `pukara_sysctl`, the hooks in `kern_exec.c`, `kern_fork.c`, `kern_sig.c`, `sys_process.c`, `kern_ktrace.c`, `kern_sysctl.c`, and OpenBSD 8.0's `fork1`, `process_new`, `sys_execve`, `single_thread_set`, `ptrace_ctrl`), not from what the spec wishes. Checked by a model checker against the invariants the spec states; every counterexample mapped to the kernel code.

## Scope of the model
State: a fixed set of process slots, each never reused (unborn, alive, dead); for each: `cell`, `next`, user IDs (real, effective, saved), group IDs (real, effective, saved), supplementary groups, threads, parent, tracer, a pending `SIGKILL`; each thread's place in a fork or an exec (between check and commit); the set `dying`; `cap`.

Actions, each split where the kernel checks and commits at different times:
- **Fork**: `ForkCheck` (`cell_fork_allowed`: dying test and count, before `fork1` may sleep) and `ForkCommit` (`process_new` puts the child on `allprocess`; `cell_fork_child` sends `SIGKILL` if the cell is dying now).
- **ThreadNew** (`__tfork`, which does not go through `fork1`).
- **Exec**: `ExecCheck` (`single_thread_set`, then `cell_exec_allowed`) and `ExecCommit` (`cell_exec_commit`; set-ID bits ignored when `cell_after_exec` is not 0).
- **SetNext** (`KERN_PUKARA_CELL` write: `pukara_privileged`, `EBUSY` for a dying cell), **SetCred** (setresuid, setresgid, setgroups under OpenBSD's rules, abstracted), **Kill** (`KERN_PUKARA_CELLKILL`, `cell_kill`, `ENOSPC` when the table is full), **LowerCap**, **Exit**.
- **Signal** (`sys_kill`, `cansignal`), **TraceAttach** (`ptrace_ctrl` PT_ATTACH), **TraceControl** (PT_CONTINUE, PT_STEP, PT_KILL, PT_DETACH: `process_checktracestate` only), **TraceMem** (`process_checkioperm`), **Ktrace** (`ktrcanset`), **List** (`kern.proc`, with each entry's parent ID), **GetPpid**.

Abstract values: user IDs {0, 1000}; group IDs {0 wheel, 2 kmem, 1000}; privileged groups {0, 2}. Configurations restrict the constants (number of slots, cells, cap, table size, which actions run) so that each property is checked on the smallest configuration that can show it.

## Properties
From the spec's "Invariants for the model" (expected verdict from the code, before checking):
| ID | Property | Kind | Expected |
|---|---|---|---|
| P1 | Containment: a process whose cell is not 0 has the same cell in the next state | action | holds |
| P2 | Inheritance: a child made by Fork has its parent's cell and next | action | holds |
| P3 | No root: no process in a cell has a user or group ID 0, in any interleaving of Exec's check and commit with SetNext and SetCred by other threads | state | holds (the single-threading closes it) |
| P4 | Authority: SetNext, Kill and LowerCap succeed only for cell 0 and effective user ID 0 | action | holds |
| P5 | Visibility: Signal, Trace (attach, control, memory), Ktrace and List from p to q succeed only if p's cell is 0 or equals q's | action | **fails**: a tracer keeps control after entering a cell |
| P6 | Dying is final: `dying` only grows; a process added to a dying cell by ForkCommit or ExecCommit has a pending `SIGKILL` before it runs | action and state | holds |
| P7 | Kill ends, in safety form: whenever a cell has processes, host root can still kill it (it is dying already, or the table has room) | state | **fails** when the table fills |
| P7L | Kill ends, as liveness: with fairness, repeated Kill of c empties c | temporal | holds when the table has room; fails for a cell refused by ENOSPC |
| P8 | Cap never rises; no step leaves more than `cap` processes in a cell | action and state | **fails**: concurrent forks, and exec into a cell; also trivially by LowerCap below the present count (a wording question for the spec) |
| P8b | No step that adds a process to a cell leaves it above `cap` | action | **fails** (concurrent forks, exec into a cell) |

Extensions taken from the audit's section 2.4 and R11 (not in the spec's list):
| ID | Property | Expected |
|---|---|---|
| X1 | No process in a cell has a privileged group (0 or kmem) | **fails** (only group 0 is refused) |
| X2 | Threads in a cell never exceed `cap` | **fails** (threads are not counted) |
| X3 | For a caller in a cell, every answer about a process outside its cell equals the answer for an unused process ID | **fails** (`ktrace` answers EPERM, not ESRCH) |
| X4 | No answer to a caller in a cell names a process outside its cell | **fails** (`kern.proc` entries and `getppid` carry the parent's ID) |

Mutation checks, to show the model can see what the prototype's own code closes (each a copy of the model with one guard removed):
| ID | Change | Expected |
|---|---|---|
| M1 | Other threads may run between ExecCheck and ExecCommit (no `single_thread_set`) | P3 fails: another thread names a cell after the check |
| M2 | No `SIGKILL` in ForkCommit for a cell that became dying (`cell_fork_child` removed) | P6 fails |
| M3 | No dying test in ExecCommit | P6 fails |

## Tooling
- TLC from `tla2tools.jar` v1.8.0, downloaded from the project's official GitHub release into its own directory; SHA-256 `71c10e61d3ffe3b55549a9915142f5e2da106449d83119ee5418524ac719aae7`, equal to the digest GitHub shows for that asset on the release page (the API was refused here). Java: Debian's `default-jdk-headless` (OpenJDK 21).
- The downloaded jar runs in a container with no network, a read-only root, all capabilities dropped, as user `nobody`, with the model mounted read-only (README rule 7: downloads are untrusted). If TLC does not run, the same state machine is checked with a small explicit-state checker in Python, labelled as a substitute.

## Pass criteria
- Each property gets a verdict from the checker, with the configuration, the number of distinct states, and for a failure the shortest trace TLC prints (breadth-first), copied into the results and mapped to the kernel functions.
- The model is a faithful reading: each action cites the kernel function it stands for; each expected verdict above that the checker contradicts is investigated and either the model or the expectation is corrected, with the reason written down.
- The mutation checks fail as expected (otherwise the model is too weak to trust its "holds").

## What cannot be tested here
- Proof for all sizes: TLC checks small configurations only (decision BT accepted this).
- Real interleavings in the kernel (locks, sleeps, the scheduler) beyond the check/commit splits named above; memory ordering of the unlocked `ps_cell` reads.
- The parts of the boundary the prototype does not separate at all (descriptors, System V IPC, terminals, sysctl beyond the table): listed as out of scope, not modelled.
