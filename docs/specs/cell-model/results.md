# The cell model, brought up to date with the kernel: results

The model of `docs/research/trials/r12-process/tla-cell-model/` (the "old model", from the prototype of 2026-12-08), changed to model the kernel as it is now: `build/stage1/ksrc`, branch `stage1-gc`, commit `e38c8ae`. It was first brought up to `stage1-gb` (`c715a78`: decisions CR, FS, GB), then to `stage1-gc` (decisions GC, GE: who set a trace, the new-cell request). It is read against `docs/specs/cell-interface.md` (rules 1 to 18, "Invariants for the model", "Known limits"). The kernel code is the authority; where it and the spec disagree, the model follows the code and the disagreement is listed below.

Files: `CellModel.tla` (the model), `MC.tla` (the processes each check starts with), `cfg/NAME.cfg` (one check each), `tlc/NAME.out` (TLC's complete output, as `run-tlc.sh` writes it), `run-tlc.sh` (the old script; only the container name prefix changed, to `cell-model-tlc-`).

## How it was checked

- TLC from `tla2tools.jar` v1.8.0. Its SHA-256, computed before the first run, is `71c10e61d3ffe3b55549a9915142f5e2da106449d83119ee5418524ac719aae7`, equal to the hash in the old `test-plan.md`. TLC reports `Version 2026.12.01.201816 (rev: faafd17)`. Breadth-first, 2 workers, `-deadlock` (deadlock not checked), at most two checks at a time.
- It ran only through `run-tlc.sh`: docker, image `postgres:17`, `--network none --read-only --cap-drop ALL`, user 65534, the model and jar mounted read-only. That script, copied as instructed, still names the host's JDK directories (`/usr/lib/jvm/java-21-openjdk-amd64`, `/etc/java-21-openjdk`) as mount sources; no other file here holds a host path. The `/tmp/tlc-...` paths in `tlc/*.out` are inside the container.
- Every `tlc/NAME.out` whose NAME has a `cfg/NAME.cfg` was run on the final model. Three files are kept as evidence of the earlier model (stage1-gb) and say so in their names: `tlc/Broad-capadd-old.out`, `tlc/Broad-rest-old-killed.out`, `tlc/Broad-rest-old-stopped.out`.

## The model (against the old one)

- **SetNext is gone. NewCell** (`pukara_sysctl()` `KERN_PUKARA_CELLNEW`) is privileged and gives `next = ++last`. There is no step if the process has more than one thread (`EBUSY`, `ps_threadcnt > 1`, since stage1-gc), if it is marked (`ECANCELED`, since stage1-gc; before, the request cleared the mark), or at the counter's end (`ENOSPC`). The guard is on `ps_threadcnt` at the request. With one thread, that thread is the one in the sysctl, so no fork or thread creation of the process can be in flight. In the model `nthr = 1` and `CanStart` give `forking = threading = 0`, and no other case exists.
- **The set `dying` is gone**: the per-process mark `dying` (`ps_celldying`), the counter `last` (`cell_last`). Two history variables that are not kernel state are used only by properties: `used` (cells some process has had) and `kc` (cells `cell_kill()` was run on).
- **Kill** (`cell_kill()`): ESRCH above `last` (no step); marks and sends SIGKILL to every process of the cell; marks the host process whose `next` is the cell.
- **Fork** stays split (`ForkCheck` = `cell_fork_allowed()`; `ForkCommit` = `process_new()` + `cell_fork_child()`). **Thread creation is now split** the same way (`ThreadCheck`, `ThreadCommit` + `cell_pending_done()`). `cell_population()` counts threads plus `ps_cellpending` (here `forking + threading`).
- **Exec** stays split. ExecCheck adds rule 4 (groups below 1000), rule 16 (no child, no orphan) and rule 18's refusal of a group leader not alone in its session. ExecCommit adds `cell_exec_shed()`: a session of its own; descriptors from 3 up and a kqueue closed; a socket's SIGIO owner cleared; and, since stage1-gc, `ktrclearstarted()` ends every trace the process is the recorded setter of, on any other process, inherited ones included. Then SIGKILL if marked, and `next = 0`.
- **ktrace (stage1-gc)**: each process has a trace file `ktf` (one of `KtrFiles`), the recorded setter `ktr` (`ps_traceby` and `ps_tracebystart`; a slot is used once, so the slot stands for that pair), and `kused` (trace files it has named). `ktrops()` records the setter only when the file changes. Trace and setter are copied at fork (`fork1()`, `KTRFAC_INHERIT`; the model always inherits, the worst case).
- **Tracing** reparents (`ps_opptr`); `ptrace`, `ktrace` and `F_SETOWN` answer ESRCH first outside the cell; the parent ID is `cell_ppid()`.
- **Mutations**: the old flags `SingleThread`, `ForkChildKill`, `ExecDyingKill`, plus one constant `Mutation` naming the guard removed.

## Verdicts

"TLC" is copied from `tlc/NAME.out`: verdict, distinct states, and "the depth of the complete state graph search" as TLC prints it. "Old" is the old model's verdict, from its `results.md`. "Kind": (a) a known limit the spec lists; (b) a fault in the model; (c) something in the kernel the spec does not list.

### Checks carried over from the old model

| Check (`cfg/`) | Asserts | TLC (`tlc/NAME.out`) | Old | Kind |
|---|---|---|---|---|
| P3 | NoRoot (and no group below 1000), with Exec's check and commit interleaved with NewCell, SetCred and a second thread; NoPrivGroup; Containment; Authority; EnterOnce | no error, 774 distinct, depth 12 | HOLDS, 1294 | |
| P5 | VisControl; TraceHold; ChildHold; AloneAtEntry | no error, 1542 distinct, depth 9 | **VIOLATED** (the tracer kept control) | gone |
| P5rest | Visibility of kill, attach, memory, ktrace, kern.proc; NoRoot; Containment; Authority | no error, 1542 distinct, depth 9 | HOLDS, 1548 | |
| P6 | DyingKilled; PendingMarked; NextUnique; NextFresh; DyingStays; Inheritance; PendingNoFork; Containment; Authority; EnterOnce | no error, 2975 distinct, depth 11 | HOLDS, 1984 | |
| P7 | KillRoom: a cell with processes, or given to one, can be killed | no error, 50 distinct, depth 6 | **VIOLATED** (table full) | gone |
| P7L-room | KillEnds (liveness), with a pending host process that enters and forks | no error, 1187 distinct, depth 12 | HOLDS, 1338 | |
| P7L-two | KillEnds with two cells; replaces P7L-full | no error, 25 distinct, depth 5 | P7L-full **VIOLATED** | gone |
| P8-control | CapHolds, ThreadCap, PopCap with forks in turn; CapTest; CapNeverRises; Inheritance | no error, 3 distinct, depth 3 | HOLDS, 3 | |
| P8-fork | CapHolds, ThreadCap, PopCap with two threads forking at once (cap 3) | no error, 3 distinct, depth 3 | **VIOLATED** | gone |
| P8-exec | CapHolds, ThreadCap: an exec into a fresh cell (cap 1) | no error, 8 distinct, depth 5 | **VIOLATED** | gone (the action is gone) |
| P8-lower | CapHolds after LowerCap | **violated** (`Invariant CapHolds is violated`), 2 distinct, depth 2 | **VIOLATED** | (a) |
| P8b-fork | CapTest, concurrent forks | no error, 3 distinct, depth 3 | **VIOLATED** (old CapAdd) | gone |
| P8b-exec | CapTest, exec that enters | no error, 8 distinct, depth 5 | **VIOLATED** (old CapAdd) | gone |
| P8b-lower | CapTest, CapNeverRises, Authority with LowerCap | no error, 2 distinct, depth 2 | HOLDS, 2 | |
| X1 | no group 0 or kmem in a cell | no error, 1947 distinct, depth 8 | **VIOLATED** | gone |
| X2 | threads of a cell within the cap | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-hold | kill, attach, kern.proc answer as an unused PID | no error, 1 distinct, depth 1 | HOLDS, 1 | |
| X3-ktrace | the same for ktrace | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-setown | the same for F_SETOWN | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-control | the same for ptrace control requests | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-mem | the same for ptrace memory and registers | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X4 | the parent ID told to a process in a cell is 0, init, or of its cell | no error, 26 distinct, depth 6 | **VIOLATED** | gone |
| Broad | every action except Fd and Ktrace together (3 slots, 2 cells); all invariants of P3, P5, P6, X4, X5-sess; Containment, Inheritance, Authority, CapNeverRises, CapTest, EnterOnce, AloneAtEntry; depth bound 12 | no violation reported; **stopped for time** at 10 minutes (`docker stop`, exit status 130), in level 10: 7,455,319 distinct states, 55,293,522 generated, 5,849,643 left on the queue (last progress line) | no violation; stopped in level 9 at 3,672,984 distinct | |

**Old checks that no longer make sense.** P7L-full and the table half of P7 needed a table of killed cells; P8-exec and P8b-exec needed a process given a cell that already had a process. Neither exists now. The replacements are named in the table. The old P6 "`dying` only grows" became the spec's per-process DyingStays plus PendingMarked. The old P2 "child gets the parent's next" is now "child gets next 0".

### New checks of the new rules

| Check (`cfg/`) | Asserts | TLC (`tlc/NAME.out`) | Kind |
|---|---|---|---|
| G-unique | NextUnique, NextFresh, NoRoot, EnterOnce, Containment: two host roots ask for cells, drop root, enter | no error, 369718 distinct, depth 16 | |
| P2-seq | Inheritance, PendingNoFork, NextUnique: one thread, Fork and NewCell | no error, 6 distinct, depth 4 | |
| P2-pending | the same, two threads | no error, 4 distinct, depth 4 | (was violated on stage1-gb; see point 1) |
| P2-thread | PendingNoFork, thread creation and NewCell, two threads | no error, 3 distinct, depth 3 | (was violated on stage1-gb) |
| P6-renew | DyingStays, DyingKilled, PendingMarked with NewCell and Kill | no error, 14 distinct, depth 6 | (was violated on stage1-gb; see point 2) |
| P5-orphan | rule 16 with an orphan: TraceHold, ChildHold, VisControl, AloneAtEntry | no error, 112 distinct, depth 8 | |
| P8b-thread | CapTest, ThreadCap, PopCap with forks and threads at once | no error, 5 distinct, depth 3 | |
| X5-sess | no session shared with a process outside the cell | no error, 3088 distinct, depth 10 | |
| X5-fd | a socket's SIGIO owner, or what a kqueue watches, is in the cell | no error, 279034 distinct, depth 13 | |
| X5-tty | the same for a terminal | **violated** (`Invariant X5Tty is violated`), depth 9 | (a) |
| X6-ktrace | X6Ktr: no process in a cell is the recorded setter of a living trace of a process it cannot see (p1 sets a trace on a host process, then enters) | no error, 11598 distinct, depth 12 | (was violated on stage1-gb; see point 3) |
| X6-inherit | X6Ktr, with the traced host process forking (its child inherits trace and setter), two files, a host root that traces too | no error, 5701828 distinct, depth 19 | |
| X6-entry | X6Entry: when p enters, no process left outside is traced into a file p named before | **violated** (`Action property X6Entry is violated`), depth 6 | (c)/filesystem, below |
| X6-file | X6File: no process in a cell has named the file a process it cannot see is traced into, at any time | **violated** (`Invariant X6File is violated`), depth 6 | stronger than any rule; below |

### Positive controls (mutations): each must be violated

| Check | Guard removed | Must break | TLC (`tlc/NAME.out`) | Trace |
|---|---|---|---|---|
| M1 | `single_thread_set()` before the exec check | NoRoot | **no error**, 774 distinct, depth 12: NO LONGER FAILS | see below |
| M1b | M1, and NewCell's thread test (M15) | NoRoot | **violated** (`Invariant NoRoot`), depth 5 | ExecCheck(p1), NewCell(p1) by the other thread, ExecCommit(p1) |
| M2 | the kill in `cell_fork_child()` | DyingKilled | **violated** (`Invariant DyingKilled`), depth 6 | ForkCheck(p2), Kill(p1,1), ForkCommit(p2) |
| M3 | SIGKILL in `cell_exec_commit()` | DyingKilled | **violated** (`Invariant DyingKilled`), depth 6 | ExecCheck(p3), Kill(p1,2), ExecCommit(p3) |
| M4 | next inherited at fork (and fork allowed) | NextUnique | **violated** (`Invariant NextUnique`), depth 4 | NewCell, ForkCheck, ForkCommit |
| M5 | fork allowed with a pending cell | PendingNoFork | **violated** (`Action property PendingNoFork`), depth 4 | NewCell, ForkCheck, ForkCommit |
| M6 | `cell_kill()` does not mark the pending process | PendingMarked | **violated** (`Invariant PendingMarked`), depth 4 | Kill(p1,2) |
| M7 | no `ps_cellpending` (the test ignores what is being made) | CapTest (and ThreadCap) | **violated** (`Action property CapTest`), depth 3 | ForkCheck(p1) twice: the second passes at 3 threads plus pending, cap 3 |
| M8 | rule 16's test | TraceHold | **violated** (`Invariant TraceHold`), depth 9 | the old P5 trace |
| M8b | rule 16's test | ChildHold | **violated** (`Invariant ChildHold`), depth 4 | p1 enters with its host child |
| M9 | `cell_ppid()` | X4Ppid | **violated** (`Invariant X4Ppid`), depth 4 | p2 enters and is told host root p1 |
| M10 | rule 4: only group 0 refused | NoPrivGroup | **violated** (`Invariant NoPrivGroup`), depth 7 | NewCell, setresgid(2,2,2), setgroups({1000}), setresuid(1000), exec: kmem goes in |
| M11 | rule 18: no new session | X5Sess | **violated** (`Invariant X5Sess`), depth 7 | p1 enters in the host's login session |
| M12 | rule 18: no descriptor shed | X5Fd | **violated** (`Invariant X5Fd`), depth 9 | a socket not among 0-2 owned by host p2 goes in |
| M13 | GB: a number given twice | NextUnique | **violated** (`Invariant NextUnique`), depth 3 | NewCell(p1), NewCell(p2) |
| M14 | `ktrclearstarted()` at entry | X6Ktr | **violated** (`Invariant X6Ktr`), depth 8 | NewCell, SetGid, SetGroups, SetUid, KtraceStart(p1,p2,"fA"), ExecCheck, ExecCommit |
| M14b | the same, inherited trace configuration | X6Ktr | **violated** (`Invariant X6Ktr`), depth 5 | ForkCheck(p2), KtraceStart(p1,p2,"fA"), ExecCheck(p1), ExecCommit(p1) |
| M15 | NewCell's thread test (`EBUSY`) | PendingNoFork | **violated** (`Action property PendingNoFork`), depth 4 | ForkCheck(p1), NewCell(p1), ForkCommit(p1): the stage1-gb trace |
| M16 | NewCell's mark test (`ECANCELED`); the mark cleared, as on stage1-gb | DyingStays | **violated** (`Action property DyingStays`), depth 5 | NewCell(p1), Kill(p1,2), NewCell(p1): the stage1-gb trace |

**M1 no longer fails, and that is TLC's verdict, not a pass.** Its trace (ExecCheck while next is 0, then a second thread's NewCell, then ExecCommit) needs NewCell from a process with two threads. Since stage1-gc that request is refused with EBUSY, so removing `single_thread_set()` alone no longer opens the window. Both guards now close it. M1b removes both and fails, so the model can still see the window.

## The four points of the stage1-gc change

1. **NewCell refused with more than one thread.** P2-pending and P2-thread now hold; on stage1-gb both were violated. M15, the stage1-gb behaviour, fails with the old trace. TLC found no trace with a fork in flight from a one-thread process. In the code none is possible: the one thread is the one making the request.
2. **The mark stays (ECANCELED).** P6-renew holds; M16, the stage1-gb behaviour, fails with the old trace.
3. **`ktrclearstarted()`.**
   - X6-ktrace holds, and so does X6-inherit, where the traced host process's child inherits the trace and its setter.
   - M14 and M14b, which leave the traces at entry, fail.
   - Not covered by the kernel's change: X6-entry and X6-file, below.
4. **CapAdd reworded as CapTest.**
   - The old property said "no step that adds a thread leaves the cell above the cap". It was violated in the old Broad run (`tlc/Broad-capadd-old.out`: ThreadCheck(p2), LowerCap(p1,1), ThreadCommit(p2), depth 5).
   - The kernel counts what it allows from the test on (`ps_cellpending`). A cap lowered between test and commit is therefore the case of rule 14, as P8-lower is: lowering removes nothing, now seen at another moment.
   - The property now says what the code promises (`CapTest`): no ForkCheck or ThreadCheck of a process in a cell passes while that cell's threads plus those being made are at or above the cap at that moment.
   - It holds on every check that carries it. M7 (the test ignores pending) violates it, as it must. The old `CapAdd` definition is kept in `CellModel.tla` for reference and used by no check.

## Violations, mapped to the kernel

**P8-lower, (a).** `LowerCap(p1, 1)` (`KERN_PUKARA_CELLMAXPROC` write in `pukara_sysctl()`) with two processes in cell 1. The spec allows it (rule 14; "LowerCap may leave a cell above cap").

**X5-tty, (a).** NewCell(p1); setresgid, setgroups, setresuid to 1000; OpenFd(p1, "tty", among 0 to 2); SetOwn(p1, p2) (`sigio_setown()`); ExecCheck; ExecCommit. `cell_exec_shed()` clears the owner of sockets and pipes only. Listed (rule 18 "Not done", Known limits). The model lets F_SETOWN on a terminal through without the controlling-terminal test OpenBSD makes.

**X6-entry** (`tlc/X6-entry.out`). Start: p1 was given cell 1 and is a user; p2 is a host user with the same IDs; p3 is host root.
1. `KtraceStart(p1, p1, "fA")`: p1 traces itself into file fA.
2. `ExecCheck(p1)`.
3. `KtraceStart(p2, p2, "fA")`: p2 traces itself into the same file. `ktrops()` records p2 as the setter, since the file is new to p2's trace.
4. `ExecCommit(p1)`: `ktrclearstarted(p1)` ends only traces whose setter is p1, so p2's trace goes on into fA, a file p1 named and, as the same user, can open by path.

p1's own setting is not the cause here: p2, a host process, chose a file the cell's user can read. The kernel promises nothing about files the host writes where a cell can read them (the filesystem is not separated; the spec's list "What the prototype does not separate yet" does not name the filesystem explicitly). I report it as (c), a hold that is not a cell-to-host hold, for a person to classify.

A case TLC did not show separately, because it stops at the first violation, is read from the code here and is not a TLC verdict. A host process H traces q into file F. Then p, before entering, makes its own KTROP_SET request on q into F. `ktrops()` leaves H as the setter ("A request that adds to a trace into the same file leaves the first one's name on it"), so `ktrclearstarted(p)` does not end q's trace into F, which p named. The model allows this step (`KtraceStart` keeps `ktr` when the file is unchanged); separating it from the trace above would need a check that records which requests p made.

**X6-file** (`tlc/X6-file.out`): ExecCheck(p1), ExecCommit(p1), KtraceStart(p1, p1, "fA") (inside the cell, its own trace), KtraceStart(p2, p2, "fA"). After p1 entered, host user p2 traces itself into the path p1 uses. This is the host's own action after entry. X6File states something no rule promises; it is kept as an observation, the same filesystem matter as X6-entry.

## Kind (c) on stage1-gb, and what became of them

- P2-pending, P2-thread (a fork or thread in flight across NewCell): gone on stage1-gc (point 1).
- P6-renew (NewCell cleared the mark): gone (point 2).
- Broad CapAdd (a fork or thread in flight across LowerCap): reclassified with the reworded property (point 4); the old output is `tlc/Broad-capadd-old.out`.

## Faults found in the model, and fixed

- X4Ppid compared the number 0 with the string `InitProc` ("Evaluating invariant X4Ppid failed"); the answer 0 is now the string `"zero"`.
- P5-orphan and M8b first started one step earlier and grew past 16 million states; they now start from a reachable later state (`OrphanSys`).
- Not a fault of the model but of the earlier statement: CapAdd (point 4).

## Abstractions, and what they can hide

- PIDs are not reused; zombies are not modelled (a zombie child would make the kernel refuse more entries, not fewer). For ktrace, the kernel identifies the setter by PID and start time; one slot per process stands for that pair.
- One descriptor per process; a file shared with another process after fork (whose owner a host process could set after entry) is not modelled.
- Sessions are named by their leader; `setpgid`, controlling terminals, `TIOCSCTTY` and the login name are not modelled. The kill in `cell_exec_shed()` for "its session changed during exec" is not reachable in the model.
- ktrace: inheritance at fork always (the worst case), `KTROP_CLEAR`/`CLEARFILE` not modelled, every trace file readable by every process that named it.
- System processes, `PTRACE_FORK`, `PT_TRACE_ME`, detach, vfork are not modelled; locks only as the check/commit splits.

## NOT RUN, or stopped

- **Broad** was stopped for time at 10 minutes (exit status 130), in level 10 with 7,455,319 distinct states, no violation; the depth-12 bound was NOT reached. It ran with `TLC_STATES` on disk. Fd and Ktrace were left out of it; their checks are X5 and X6.
- The stage1-gb broad runs are kept as evidence: `tlc/Broad-capadd-old.out` (CapAdd violated, depth 5); `tlc/Broad-rest-old-killed.out` (exit status 137 about 4 minutes in, level 9, 4,459,053 distinct; cause not shown in the output); `tlc/Broad-rest-old-stopped.out` (stopped at 10 minutes, level 10, 9,307,291 distinct).
- No check of the same-file setter case read from the code (under X6-entry) on its own.
- Nothing ran on the PukaraBSD image. No check with more than 4 slots or 3 cells.
