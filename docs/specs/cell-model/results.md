# The cell model, brought up to date with the kernel: results

The model of `docs/research/trials/r12-process/tla-cell-model/` (the "old model", from the prototype of 2026-12-08), changed to model the kernel as it is now: `build/stage1/ksrc`, branch `stage1-gc`, commit `e38c8ae`. It was first brought up to `stage1-gb` (`c715a78`: decisions CR, FS, GB), then to `stage1-gc` (decisions GC, GE: who set a trace, the new-cell request), then to `stage1-gk` for decision GL only (`ktrclearvnode()`: at entry, every trace into a file the entering process keeps as descriptor 0, 1 or 2 ends; `git diff stage1-gc stage1-gk -- sys/kern/kern_ktrace.c sys/kern/kern_pukara.c sys/sys/ktrace.h`). The other changes between those branches (GK, GM) are not modelled. Then to `stage1-gn` for decision GN (`cell_file_tty()`, the end of `cell_exec_allowed()`, the widened SIGIO clearing in `cell_exec_shed()`; `git diff stage1-gk stage1-gn -- sys/kern/kern_pukara.c`), and its second look at commit (`e2fa94b`). It is read against `docs/specs/cell-interface.md` (rules 1 to 18, "Invariants for the model", "Known limits"). The kernel code is the authority; where it and the spec disagree, the model follows the code and the disagreement is listed below.

Files: `CellModel.tla` (the model), `MC.tla` (the processes each check starts with), `cfg/NAME.cfg` (one check each), `tlc/NAME.out` (TLC's complete output, as `run-tlc.sh` writes it), `run-tlc.sh` (the old script; the container name prefix changed, to `cell-model-tlc-`, and it takes TLC_WORKERS, TLC_CPUS, TLC_HEAP from the environment, defaults 2, 2, 2g, memory limit the heap plus 1 GB; every run here used the defaults).

## How it was checked

- TLC from `tla2tools.jar` v1.8.0. Its SHA-256, computed before the first run, is `71c10e61d3ffe3b55549a9915142f5e2da106449d83119ee5418524ac719aae7`, equal to the hash in the old `test-plan.md`. TLC reports `Version 2026.12.01.201816 (rev: faafd17)`. Breadth-first, 2 workers, `-deadlock` (deadlock not checked), at most two checks at a time.
- It ran only through `run-tlc.sh`, whose exit status is 0 whatever TLC found (the verdict is the end of each `.out` file): docker, image `postgres:17`, `--network none --read-only --cap-drop ALL`, user 65534, the model and jar mounted read-only. That script, copied as instructed, still names the host's JDK directories (`/usr/lib/jvm/java-21-openjdk-amd64`, `/etc/java-21-openjdk`) as mount sources; no other file here holds a host path. The `/tmp/tlc-...` paths in `tlc/*.out` are inside the container.
- Every `tlc/NAME.out` whose NAME has a `cfg/NAME.cfg`, except `Broad.out`, was run on 2026-12-13 on the model as it is now: the stage1-gn model with that day's corrections ("The model against the kernel" and "The model read against the source", below), two at a time; X6-inherit alone, with more room. `S-X6-ktrace.out` was run on 2026-12-14 with more room, and five configurations (`S-X5-*`, `S-X6-*`) have no output of a finished run (below). `tlc/Broad.out` is a run on the model as it is now, from 2026-12-14 03:10 UTC to TLC's own end 16 hours 25 minutes later, with 6 workers (Broad does not use `KtrFile`, Ktrace or Fd). The run before those corrections, stopped at two hours on 2026-12-12, is kept as `tlc/Broad-20261212-stopped.out`. Three files are kept as evidence of the earlier model (stage1-gb) and say so in their names: `tlc/Broad-capadd-old.out`, `tlc/Broad-rest-old-killed.out`, `tlc/Broad-rest-old-stopped.out`.

## The model (against the old one)

- **SetNext is gone. NewCell** (`pukara_sysctl()` `KERN_PUKARA_CELLNEW`) is privileged and gives `next = ++last`. There is no step if the process has more than one thread (`EBUSY`, `ps_threadcnt > 1`, since stage1-gc), if it is marked (`ECANCELED`, since stage1-gc; before, the request cleared the mark), or at the counter's end (`ENOSPC`). The guard is on `ps_threadcnt` at the request. With one thread, that thread is the one in the sysctl, so no fork or thread creation of the process can be in flight. In the model `nthr = 1` and `CanStart` give `forking = threading = 0`, and no other case exists.
- **The set `dying` is gone**: the per-process mark `dying` (`ps_celldying`), the counter `last` (`cell_last`). Two history variables that are not kernel state are used only by properties: `used` (cells some process has had) and `kc` (cells `cell_kill()` was run on).
- **Kill** (`cell_kill()`): ESRCH above `last` (no step); marks and sends SIGKILL to every process of the cell; marks the host process whose `next` is the cell.
- **Fork** stays split (`ForkCheck` = `cell_fork_allowed()`; `ForkCommit` = `process_new()` + `cell_fork_child()`). **Thread creation is now split** the same way (`ThreadCheck`, `ThreadCommit` + `cell_pending_done()`). `cell_population()` counts threads plus `ps_cellpending` (here `forking + threading`).
- **Exec** stays split. ExecCheck adds rule 4 (groups below 1000), rule 16 (no child, no orphan) and rule 18's refusal of a group leader not alone in its session. ExecCommit adds `cell_exec_shed()`: a session of its own; descriptors from 3 up and a kqueue closed; a socket's SIGIO owner cleared; and, since stage1-gc, `ktrclearstarted()` ends every trace the process is the recorded setter of, on any other process, inherited ones included. Then SIGKILL if marked, and `next = 0`.
- **ktrace (stage1-gc)**: each process has a trace file `ktf` (one of `KtrFiles`), the recorded setter `ktr` (`ps_traceby` and `ps_tracebystart`; a slot is used once, so the slot stands for that pair), and `kused` (trace files it has named). `ktrops()` records the setter only when the file changes. Trace and setter are copied at fork (`fork1()`, `KTRFAC_INHERIT`; the model always inherits, the worst case).
- **Tracing** reparents (`ps_opptr`); `ptrace`, `ktrace` and `F_SETOWN` answer ESRCH first outside the cell; the parent ID is `cell_ppid()`.
- **GL (stage1-gk)**: two record fields and one action. `kf` is a trace file the process holds open as one of descriptors 0 to 2 (so the exec that enters keeps it); `kin` is history, not kernel state: TRUE when `kf` was held at the process's entry, FALSE when it was opened afterwards. `KtrOpen(p, f)` (action name `KtrFile`, only in the GL checks) is open(2) of a trace file by its path, by any process (file permissions not modelled), when it holds none. Both are copied at fork. In `ExecCommit`, for an exec that enters, `ktrclearvnode()` ends every trace into `kf`, of any process, p's own included, whoever set it. Mutation M17 (`NoKtrVnode`) leaves those traces.
- **GN (stage1-gn)**: one new variable `tt`, the one terminal: `tt.sess` the session that controls it (t_session), `tt.pg` its foreground group (t_pgrp, named by a process of the group); both NoProc at the start. A descriptor of kind `tty` is that terminal (either side of a pseudo-terminal, or the console: one object). New actions, under `Fd`: `TakeCtty(p)` (TIOCSCTTY: a session leader, or any process of the host's login session, whose leader is not a slot, takes the terminal no session controls; its group becomes the foreground group) and `TtySetPgrp(p, q)` (F_SETOWN or TIOCSPGRP on the terminal, with OpenBSD's controlling-terminal test). `SetOwn` is now for sockets only: until stage1-gk the model let F_SETOWN on a terminal through without that test, which is how the old X5-tty trace was made. `EntryRefused` adds GN's test (`TtyHeld`: the kept descriptor among 0-2 is the terminal and `tt.sess` or `tt.pg` is set). Mutation M18 (`NoTtyCheck`) drops it. At ExecCommit (e2fa94b), if the kept terminal is then held, the descriptor is closed and SIGKILL is pending; M19 (`NoTtyRecheck`) drops that. The widened SIGIO clearing (a device that is no terminal) is not modelled: there is no such descriptor kind.
- **Mutations**: the old flags `SingleThread`, `ForkChildKill`, `ExecDyingKill`, plus one constant `Mutation` naming the guard removed.

## Verdicts

**Counts** (the stage1-gn model with e2fa94b and the corrections of 2026-12-13, from `tlc/*.out`; Broad apart, below): 66 checks: the 62 of "The model against the kernel" and four added in "The model read against the source" (X5-tty-sess, M20, M20b, M21), all run on 2026-12-13. 37 find no error (M1 among them). 25 mutations: 24 found violated; M1 finds no error, as explained below. Known-limit violations, on purpose: 5 (P8-lower, X5-tty-late, X6-entry, X6-file, X6-path). No other check is violated.

"TLC" is copied from `tlc/NAME.out`: verdict, distinct states, and "the depth of the complete state graph search" as TLC prints it. "Old" is the old model's verdict, from its `results.md`. "Kind": (a) a known limit the spec lists; (b) a fault in the model; (c) something in the kernel the spec does not list.

### Checks carried over from the old model

| Check (`cfg/`) | Asserts | TLC (`tlc/NAME.out`) | Old | Kind |
|---|---|---|---|---|
| P3 | NoRoot (and no group below 1000), with Exec's check and commit interleaved with NewCell, SetCred and a second thread; NoPrivGroup; Containment; Authority; EnterOnce | no error, 1763 distinct, depth 12 | HOLDS, 1294 | |
| P5 | VisControl; TraceHold; ChildHold; AloneAtEntry | no error, 3480 distinct, depth 10 | **VIOLATED** (the tracer kept control) | gone |
| P5rest | Visibility of kill, attach, memory, ktrace, kern.proc; NoRoot; Containment; Authority | no error, 3480 distinct, depth 10 | HOLDS, 1548 | |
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
| X1 | no group 0 or kmem in a cell | no error, 4207 distinct, depth 9 (1947 before the corrections of 2026-12-13) | **VIOLATED** | gone |
| X2 | threads of a cell within the cap | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-hold | kill, attach, kern.proc answer as an unused PID | no error, 1 distinct, depth 1 | HOLDS, 1 | |
| X3-ktrace | the same for ktrace | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-setown | the same for F_SETOWN | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-control | the same for ptrace control requests | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X3-mem | the same for ptrace memory and registers | no error, 1 distinct, depth 1 | **VIOLATED** | gone |
| X4 | the parent ID told to a process in a cell is 0, init, or of its cell | no error, 32 distinct, depth 6 | **VIOLATED** | gone |
| Broad | every action except Fd and Ktrace together (3 slots, 2 cells); all invariants of P3, P5, P6, X4, X5-sess; Containment, Inheritance, Authority, CapNeverRises, CapTest, EnterOnce, AloneAtEntry; depth bound 12 | no error, to TLC's own end: 216,184,803 distinct states, 5,602,547,615 generated, none left on the queue, depth 12, which is the bound; 16 hours 25 minutes (2026-12-14, 6 workers, a 7,282 MB heap as TLC printed it). TLC keeps a 64-bit fingerprint of each state and not the state, and gives its own estimate of the chance that two states shared one, so that a state was not searched: 0.063 as calculated from the counts, 0.0041 from the fingerprints it saw. The runs before it, each stopped and none with a violation, are under "NOT RUN, or stopped" | no violation; stopped in level 9 at 3,672,984 distinct | |

**Old checks that no longer make sense.** P7L-full and the table half of P7 needed a table of killed cells; P8-exec and P8b-exec needed a process given a cell that already had a process. Neither exists now. The replacements are named in the table. The old P6 "`dying` only grows" became the spec's per-process DyingStays plus PendingMarked. The old P2 "child gets the parent's next" is now "child gets next 0".

### New checks of the new rules

| Check (`cfg/`) | Asserts | TLC (`tlc/NAME.out`) | Kind |
|---|---|---|---|
| G-unique | NextUnique, NextFresh, NoRoot, EnterOnce, Containment: two host roots ask for cells, drop root, enter | no error, 1815424 distinct, depth 17 | |
| P2-seq | Inheritance, PendingNoFork, NextUnique: one thread, Fork and NewCell | no error, 6 distinct, depth 4 | |
| P2-pending | the same, two threads | no error, 4 distinct, depth 4 | (was violated on stage1-gb; see point 1) |
| P2-thread | PendingNoFork, thread creation and NewCell, two threads | no error, 3 distinct, depth 3 | (was violated on stage1-gb) |
| P6-renew | DyingStays, DyingKilled, PendingMarked with NewCell and Kill | no error, 14 distinct, depth 6 | (was violated on stage1-gb; see point 2) |
| P5-orphan | rule 16 with an orphan: TraceHold, ChildHold, VisControl, AloneAtEntry | no error, 165 distinct, depth 8 | |
| P8b-thread | CapTest, ThreadCap, PopCap with forks and threads at once | no error, 5 distinct, depth 3 | |
| X5-sess | no session shared with a process outside the cell | no error, 6968 distinct, depth 11 | |
| X5-fd | a socket's SIGIO owner, or what a kqueue watches, is in the cell | no error, 588384 distinct, depth 16 (261546 before the corrections of 2026-12-13; 279034, depth 13 before GN: F_SETOWN on a terminal is now TtySetPgrp, and the terminal is shared) | |
| X5-tty-check | X5TtyCheck (GN, as the code promises): an ExecCheck that will enter passes only if the terminal kept among 0-2 is controlled by no session and has no foreground group | no error, 588384 distinct, depth 16 | |
| X5-tty | X5Tty, **reworded** for GN's second look (e2fa94b): no process that runs a program in a cell holds, from entry, a terminal a session controlled at entry (an exec that enters with one leaves the process without the descriptor and with SIGKILL pending) | no error, 588384 distinct, depth 16 (on stage1-gn, worded "free at commit", violated: the check-to-commit window) | |
| X5-tty-late | X5TtyHold (the old X5Tty's meaning, as a state): a cell process holding the terminal finds it controlled by no session or its own, and its foreground group in its cell | **violated** (`Invariant X5TtyHold is violated`), 305676 distinct, depth 10 | (a): what GN leaves open, below |
| X6-ktrace | X6Ktr: no process in a cell is the recorded setter of a living trace of a process it cannot see (p1 sets a trace on a host process, then enters) | no error, 26528 distinct, depth 15 | (was violated on stage1-gb; see point 3) |
| X5-tty-sess | X5Tty, X5TtyCheck, X5TtyOwn, X5Sess: as X5-tty, with `setsid` among the steps, so that the process can lead a session of its own and make the terminal that session's (added 2026-12-13: until then no check had both a session of one's own and a terminal) | no error, 2557956 distinct, depth 17 | |
| X6-inherit | X6Ktr, with the traced host process forking (its child inherits trace and setter), two files, a host root that traces too | no error, 12245828 distinct, depth 22 | |
| X6-entry | X6Entry: when p enters, no process left outside is traced into a file p named before | **violated** (`Action property X6Entry is violated`), 7751 distinct, depth 6 | (c)/filesystem: the path route at entry, still open after GL; below |
| X6-kept | X6Kept (GL): when p enters holding a trace file as descriptor 0-2, no process left outside is traced into it, whoever set the trace; and X6Ktr. p1 given cell 1, host user p2, host root p3, two files | no error, 1816272 distinct, depth 18 | |
| X6-path | X6Path: no process in a cell holds, opened by its path after entry, the file a process it cannot see is traced into by a trace another process set | **violated** (`Invariant X6Path is violated`), 904 distinct, depth 5 | (a)-like: the route GL leaves open, below |
| X6-file | X6File: no process in a cell has named the file a process it cannot see is traced into, at any time | **violated** (`Invariant X6File is violated`), 3849 distinct, depth 6 | still open after GL; stronger than any rule; below |

### Positive controls (mutations): each must be violated

| Check | Guard removed | Must break | TLC (`tlc/NAME.out`) | Trace |
|---|---|---|---|---|
| M1 | `single_thread_set()` before the exec check | NoRoot | **no error**, 1763 distinct, depth 12: NO LONGER FAILS | see below |
| M1b | M1, and NewCell's thread test (M15) | NoRoot | **violated** (`Invariant NoRoot`), depth 5 | ExecCheck(p1), NewCell(p1) by the other thread, ExecCommit(p1) |
| M2 | the kill in `cell_fork_child()` | DyingKilled | **violated** (`Invariant DyingKilled`), depth 6 | ForkCheck(p2), Kill(p1,1), ForkCommit(p2) |
| M3 | SIGKILL in `cell_exec_commit()` | DyingKilled | **violated** (`Invariant DyingKilled`), depth 6 | ExecCheck(p3), Kill(p1,2), ExecCommit(p3) |
| M4 | next inherited at fork (and fork allowed) | NextUnique | **violated** (`Invariant NextUnique`), depth 4 | NewCell, ForkCheck, ForkCommit |
| M5 | fork allowed with a pending cell | PendingNoFork | **violated** (`Action property PendingNoFork`), depth 4 | NewCell, ForkCheck, ForkCommit |
| M6 | `cell_kill()` does not mark the pending process | PendingMarked | **violated** (`Invariant PendingMarked`), depth 4 | Kill(p1,2) |
| M7 | no `ps_cellpending` (the test ignores what is being made) | CapTest (and ThreadCap) | **violated** (`Action property CapTest`), depth 3 | ForkCheck(p1) twice: the second passes at 3 threads plus pending, cap 3 |
| M8 | rule 16's test | TraceHold | **violated** (`Invariant TraceHold`), depth 8 | the old P5 trace |
| M8b | rule 16's test | ChildHold | **violated** (`Invariant ChildHold`), depth 5 | p1 enters with its host child |
| M9 | `cell_ppid()` | X4Ppid | **violated** (`Invariant X4Ppid`), depth 4 | p2 enters and is told host root p1 |
| M10 | rule 4: only group 0 refused | NoPrivGroup | **violated** (`Invariant NoPrivGroup`), depth 7 | NewCell, setresgid(2,2,2), setgroups({2}), setresuid(1000), exec: kmem goes in |
| M11 | rule 18: no new session | X5Sess | **violated** (`Invariant X5Sess`), depth 7 | p1 enters in the host's login session |
| M12 | rule 18: no descriptor shed | X5Fd | **violated** (`Invariant X5Fd`), depth 9 | a socket not among 0-2 owned by host p2 goes in |
| M13 | GB: a number given twice | NextUnique | **violated** (`Invariant NextUnique`), depth 3 | NewCell(p1), NewCell(p2) |
| M14 | `ktrclearstarted()` at entry | X6Ktr | **violated** (`Invariant X6Ktr`), depth 8 | NewCell, SetGid, SetGroups, SetUid, KtraceStart(p1,p2,"fA"), ExecCheck, ExecCommit |
| M14b | the same, inherited trace configuration | X6Ktr | **violated** (`Invariant X6Ktr`), depth 5 | ForkCheck(p2), KtraceStart(p1,p2,"fA"), ExecCheck(p1), ExecCommit(p1) |
| M17 | GL: `ktrclearvnode()` at entry | X6Kept | **violated** (`Action property X6Kept is violated`), 8535 distinct, depth 5 | KtraceStart(p2,p2,"fA"), KtrOpen(p1,"fA"), ExecCheck(p1), ExecCommit(p1): p2's trace into the file p1 keeps goes on |
| M18 | GN: the terminal test in `cell_exec_allowed()` | X5TtyCheck | **violated** (`Action property X5TtyCheck is violated`), 149778 distinct, depth 8 | NewCell, setresgid, setgroups, setresuid (p1), OpenFd(p1,"tty",0-2), TakeCtty(p1), ExecCheck(p1) passes |
| M19 | GN's second look in `cell_exec_shed()` (e2fa94b) | X5Tty | **violated** (`Action property X5Tty is violated`), 321273 distinct, depth 10 | the stage1-gn window: NewCell, setresgid, setgroups, setresuid (p1), OpenFd(p2,"tty"), OpenFd(p1,"tty",0-2), ExecCheck(p1), TakeCtty(p2), ExecCommit(p1) |
| M20 | the cell's rule that set-ID bits are ignored (`check_exec()`: `cell_after_exec() != 0`) | NoRoot | **violated** (`Invariant NoRoot is violated`), 2751 distinct, depth 9 | ExecCheck(p1,"plain"), ExecCommit(p1), NewCell, setresgid, setgroups, setresuid (p1), ExecCheck(p1,"suid0"), ExecCommit(p1): in the cell with effective ID 0 |
| M20b | the same | NoPrivGroup | **violated** (`Invariant NoPrivGroup is violated`), 6503 distinct, depth 7 | the same with ExecCheck(p1,"sgid0"): in the cell with group 0 |
| M21 | the terminal in `cell_session_alone()` | X5TtyOwn | **violated** (`Action property X5TtyOwn is violated`), 997768 distinct, depth 10 | NewCell, SetSid, setresgid, setgroups, setresuid (p1), OpenFd(p1,"tty", not among 0-2), TakeCtty(p1), ExecCheck(p1), ExecCommit(p1): in the cell, and the terminal still its session's |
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

## Decision GL (stage1-gk)

- **Closed by GL**: X6-kept holds: a host process traced (by itself, by host root, or by anyone) into a file the entering process keeps as descriptor 0, 1 or 2 is no longer traced into it once the exec commits. M17, without `ktrclearvnode()`, fails on the shortest such trace.
- **Still open, and which check shows it**:
  - X6-path (new, violated on purpose): ExecCheck(p1), ExecCommit(p1), KtraceStart(p3, p2, "fA") (host root traces host user p2 into fA), KtrOpen(p1, "fA") (p1, in the cell, opens fA by its path). GL acts only at entry, on descriptors held then; a file opened by path afterwards is not covered. Whether the cell's user can open the file is the filesystem's matter, which the kernel does not separate yet (the model lets everyone open every trace file).
  - X6-entry (unchanged, still violated, same trace): p1 *named* fA in its own ktrace request but does not *hold* it at entry, so neither `ktrclearstarted()` nor `ktrclearvnode()` ends p2's trace; p1 can open fA by path later. This is the path route seen at the moment of entry.
  - X6-file (unchanged, still violated, same trace): a host process traces into a path a cell process uses, after the entry. GL cannot reach a host action after entry.

## Decision GN (stage1-gn)

- **The old X5Tty** ("a terminal a cell process holds has its SIGIO owner in the cell") also forbade nothing GN allows, but it was stated on a per-descriptor owner the model let anyone set. It is reworded: **X5Tty** is now "at the commit of an exec that enters, the kept terminal is controlled by no session and has no foreground group", and **X5TtyCheck** is the same at the check, where the code tests. The old meaning, as a state about the cell's terminal at any time, is kept as **X5TtyHold** (X5-tty-late). A terminal without a session that the cell's process then makes its own is allowed by all three.
- **What holds**: X5-tty-check and X5-tty. M18 fails: a process with a terminal it controls passes the check. M19 fails: without the second look, the window.
- **What GN leaves open**:
  1. ~~The check-to-commit window~~: closed by e2fa94b (X5-tty holds; M19 shows the window without the second look).
  2. **A host session takes the terminal after entry, before the cell's process does** (X5-tty-late, violated): GN tests only at entry. The cell's process, which leads its own session, competes with any host session leader for TIOCSCTTY; whoever is first holds it.
  3. **A terminal opened by its path inside the cell** (also X5-tty-late): a host-controlled terminal, or the other side of one, opened after entry is not tested. Whether the cell's user can open it is the filesystem's matter (device permissions are not modelled).
  4. Not modelled: a terminal whose session ended (the model never clears `tt`, which only makes more entries refused); `/dev/tty` (no terminal behind it for the entering process, by the code's comment); several terminals; revoke(2).

## Violations, mapped to the kernel

**P8-lower, (a).** `LowerCap(p1, 1)` (`KERN_PUKARA_CELLMAXPROC` write in `pukara_sysctl()`) with two processes in cell 1. The spec allows it (rule 14; "LowerCap may leave a cell above cap").

**X5-tty: the check-to-commit window, found on stage1-gn and closed by e2fa94b.** On stage1-gn, with X5Tty worded "free at commit", TLC found: NewCell(p1); setresgid, setgroups, setresuid to 1000; OpenFd(p2, "tty"); OpenFd(p1, "tty", among 0 to 2); ExecCheck(p1) passes; TakeCtty(p2) (the host session takes the terminal while exec sleeps); ExecCommit(p1). `cell_exec_allowed()` runs at `kern_exec.c` line 392, long before the commit. Commit e2fa94b adds a second look in `cell_exec_shed()`: a terminal among 0 to 2 that a session controls at commit is closed and the process gets SIGKILL before it runs (logged), like rule 18's session look. The model does the same (`ttykill` in ExecCommit). X5Tty is now worded to what the code promises: no process that runs a program in a cell holds, from entry, a terminal a session controlled at entry; the process may enter, but without the descriptor and killed. It holds. M19 removes the second look and fails with the very trace above.

**X5-tty-late, (a)** (`tlc/X5-tty-late.out`): p1 enters with no terminal; then OpenFd(p1, "tty") (opened by its path inside the cell, not among 0-2 here, which does not matter after entry); OpenFd(p2, "tty"); TakeCtty(p2): the host session takes the terminal the cell holds. The same holds when the terminal is already the host's before the cell opens it. GN acts only at entry, on descriptors held then.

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

## The model against the kernel (2026-12-13)

Until this date the model had been compared with the kernel only by reading. `replay/` now plays runs of the model against the kernel and compares every answer (`replay/README.md`: what is played, what is compared, what is not, the numbers). What it changed here:

| The kernel (file under `sys/kern`) | The model before | Now |
|---|---|---|
| `fdcopy()` (`kern_descrip.c`) does not give a kqueue to the child of a fork. | The child held it. | `ForkCommit` leaves a kqueue out. |
| `exit1()` (`kern_exit.c`) sends SIGKILL to every process its caller was tracing. | The traced process lived on. | `Exit` marks it killed. |
| `ptrace_ctrl()` (`sys_process.c`), `PT_ATTACH`, rule (7): an ancestor of the caller, which a tracer is, cannot be attached to (`EINVAL`). | Allowed. | `AttachAns` has the kernel's tests in the kernel's order. |
| The same, rule (5.5): any descendant (`inferior()`) may be attached to, and a traced process hangs under its tracer. | Only a child (`EPERM` otherwise). **The model refused what the kernel allows**, so no check had searched those runs. | `Inferior(q, p)`. |
| The same, rule (5): a process that has set an ID since its exec (`PS_SUGID`), or whose IDs differed at it (`PS_SUGIDEXEC`), is not for another user; `cansignal()` (`kern_sig.c`) counts only the real ID of such a process; `ktrcanset()` (`kern_ktrace.c`) refuses it. | Not modelled. | Two fields, `sugid` and `sugidx`: set by `setresuid` and `setresgid` that change an ID and by every `setgroups`, inherited at fork, set or cleared at exec as `kern_exec.c` does. |

The 62 checks were run again on the model so changed: the same 62 verdicts (36 no error, 26 violated, each as before). Of the 36 checks that find no error, 13 now search more states than before and none fewer (10,510,208 distinct states in all, 8,067,729 before); the tables above have the new numbers. For a violated check the number is where TLC stopped, which differs from run to run (two workers). Broad was not run again then; `tlc/Broad.out` is its later run, on 2026-12-14, on the model with these changes (above).

Still only read, not played: every run with something between a check and its commit (the split steps are what most checks are about); the terminal; a ktrace that succeeds; a socket after a fork; more than one thread; set-ID programs.

## The model read against the source (2026-12-13)

The replay plays no run with something between a check and its commit, no terminal, no trace that succeeds, no second thread and no set-ID program. For those the model was read against `build/stage1/ksrc/sys/kern` by two readers that took no part in writing it (agents, each given the model, the source and a list of steps to compare, not the builder's conclusions): one for the rules of OpenBSD the model depends on (set-ID at exec, the calls that set IDs, what a fork inherits, `PT_ATTACH`, `cansignal()`, `ktrcanset()`, `exit1()`), one for the project's own (the request for a cell, the exec that enters and its two halves, fork and thread creation, the kill of a cell, the cap, the terminal). Every difference they named was then looked up in the source by the builder before the model was touched. Ten of the thirteen parts agree. Four differences hold; in each the model allowed more than the kernel does:

| The kernel | The model before | Now |
|---|---|---|
| `proc_cansugid()` (`kern_prot.c`): a traced process gets no IDs from a set-ID program; `kern_exec.c` then clears `PS_SUGID`. | It got them, and `sugid`. | `setid` in `ExecCommit` wants `tracer = NoProc`. |
| `kern_exec.c`: a set-ID exec ends the process's ktrace unless root set it (`KTRFAC_ROOT`). | The trace went on. | `ktend` in `ExecCommit`. |
| `ktrcanset()` (`kern_ktrace.c`): a trace root set is closed to every caller but root. | Not modelled. | A field `ktroot`, set by a request of host root (`sys_ktrace()`: `suser()`), kept until the trace ends, inherited at fork with the trace. |
| `cell_session_alone()` (`kern_pukara.c`): the session of a process that enters controls no terminal (`s_ttyvp`, `s_ttyp`), whichever descriptor the terminal is. | `SessAlone` left the terminal out: a process that leads its session, takes a terminal held above descriptor 2 and then execs was let in, and was in the cell with the terminal still its session's. | `SessAlone` wants `tt.sess # p`. New property X5TtyOwn, check X5-tty-sess, control M21. |

Two things the reading showed about the checks, not the model:

- **No check ran a set-ID program.** Every configuration had `ExecFiles = {"plain"}`, so the rule that a cell ignores set-ID bits, which the model has, was in no check. Now: `mk-setid.py` writes `cfg/S-NAME.cfg` from `cfg/NAME.cfg` with the set-ID programs added, for the 19 checks that exec and find no error; and M20 and M20b remove the rule and must be violated (they are: a process enters its cell and execs a program that is set-user-ID root, or set-group-ID 0).
- **No check had both a session of one's own and a terminal.** The checks with terminals (X5-fd, X5-tty and theirs) have no `setsid` step, so the process stays in the host's session and the fourth difference could not show. X5-tty-sess has both.

After these changes every check but Broad was run again (2026-12-13, the outputs in `tlc/`). The 62 checks there were gave the same 62 verdicts; the four added here (X5-tty-sess, M20, M20b, M21) give those in the tables above. Of the 36 of the 62 that find no error, 33 search exactly the states they did; X6-ktrace searches 26,528 (15,804 before), X6-kept 1,816,272 (1,185,840) and X6-inherit 12,245,828 (5,701,828), each because host root's request now changes a trace it adds to (17,695,364 distinct states in the 36, 10,510,208 before). X6-inherit no longer fits `run-tlc.sh`'s defaults (the container's memory limit ended it at 3.5 million states); its output is of a run with the states on disk, 4 workers and a 4 GB heap. The new ones:

| Check | TLC (`tlc/NAME.out`) |
|---|---|
| S-M1, S-P3 | no error, 2955 distinct, depth 12 (the check without set-ID programs: 1763) |
| S-P5-orphan | no error, 7250 distinct, depth 16 (165) |
| S-P5, S-P5rest | no error, 6213632 distinct, depth 18 (3480) |
| S-P6 | no error, 47894 distinct, depth 13 (2975) |
| S-P7L-room | no error, 49442 distinct, depth 16 (1187) |
| S-P8-exec, S-P8b-exec | no error, 32 distinct, depth 5 (8) |
| S-X1 | no error, 8482 distinct, depth 8 (4207) |
| S-X4 | no error, 184 distinct, depth 8 (32) |
| S-G-unique | no error, 3924376 distinct, depth 16 (1815424) |
| S-X5-sess | no error, 8297472 distinct, depth 19 (6968) |
| S-X6-ktrace | no error, 38388736 distinct, depth 20 (26528) |

**Five of the 19 set-ID variants have no verdict**: S-X5-fd, S-X5-tty, S-X5-tty-check, S-X6-inherit and S-X6-kept. On `run-tlc.sh`'s defaults these five and S-X6-ktrace each ended on the 1 GB of state files or on the container's memory limit, between 2 and 5 million distinct states in, with no violation found until then. On 2026-12-14 they were run again one at a time with the states on disk, 4 workers and a 4 GB heap, each stopped if still running after 75 minutes:

| Check | What the run with more room gave |
|---|---|
| S-X6-ktrace | no error, 38388736 distinct, depth 20, in 29 minutes (plain: 26528) |
| S-X5-tty | **stopped** at 75 minutes: level 13, 126,207,525 distinct states, 64,549,908 on the queue, no violation (`tlc/S-X5-tty-stopped.out`) |
| S-X5-fd | **stopped** by the builder after 18 minutes, at 43,454,973 distinct states, level 12, no violation: it searches the states S-X5-tty does (the plain three search 588,384 each), and that run had not ended at three times as many |
| S-X5-tty-check | **not run**, for the same reason |
| S-X6-kept | **stopped** at 75 minutes: level 15, 89,692,882 distinct states, 30,763,894 on the queue, no violation. Run again later that day with 6 workers and an 8 GB heap and no limit of time, and **stopped** after 1 hour 30 minutes when its state files had left 8 GB free on the build's disk: level 17, 153,716,019 distinct states, 34,519,858 on the queue, still about a million new states a minute, no violation (`tlc/S-X6-kept-stopped.out` is this second run) |
| S-X6-inherit | **stopped** at 75 minutes: level 12, 86,268,667 distinct states, 55,268,992 on the queue, no violation (`tlc/S-X6-inherit-stopped.out`) |

A stopped run is no verdict: it says only that nothing was found in the states reached. How many states these checks have is not known; S-X6-ktrace has about 1,450 times its plain check's. What stops them here is the disk: the second run of S-X6-kept had 5 GB of state files when it was stopped, and the other four, which were to follow it, were not started for that reason. The five configurations are here; three have the output of the stopped run in `tlc/`, named so.

A set-ID program makes a check much larger because any host process can then become root again and take any IDs. The played runs are not touched by the changes: the 3,600 runs of `replay/`, made again from this model with the same seeds, are the same 57,080 steps with the same answers (three of the nine files are the same byte for byte; the other six were made before the answers got an eighteenth field and differ in that field's presence only). Broad has no ktrace step, no terminal and only plain programs, so its states are the same but for one field that stays FALSE.

What the readers said they did not get to: the `FIOSETOWN` branch of the terminal code; whether `fork1()` holds the kernel lock between `process_new()` and `cell_fork_child()` (inferred from the assertions); whether `SINGLE_DEEP` waits for a thread asleep in `uvm_uarea_alloc()` (inferred). Two more places where the model allows more than the kernel were named and are left as they are, listed under the abstractions: the kernel counts a child twice for a moment at fork, and a descriptor marked close-on-fork is copied. One place where it allows less was named too: a process with SIGKILL pending starts no call in the model; it was tried without that (the abstractions, below).

## Faults found in the model, and fixed

- X4Ppid compared the number 0 with the string `InitProc` ("Evaluating invariant X4Ppid failed"); the answer 0 is now the string `"zero"`.
- P5-orphan and M8b first started one step earlier and grew past 16 million states; they now start from a reachable later state (`OrphanSys`).
- Not a fault of the model but of the earlier statement: CapAdd (point 4).

## Abstractions, and what they can hide

- PIDs are not reused; zombies are not modelled (a zombie child would make the kernel refuse more entries, not fewer). For ktrace, the kernel identifies the setter by PID and start time; one slot per process stands for that pair.
- One descriptor per process; a file shared with another process after fork (whose owner a host process could set after entry) is not modelled.
- Sessions are named by their leader; `setpgid` and the login name are not modelled. Controlling terminals: one terminal, `TakeCtty` and `TtySetPgrp` (GN); the session's own terminal pointer, TIOCNOTTY, the end of a session and revoke(2) are not. The kill in `cell_exec_shed()` for "its session changed during exec" is not reachable in the model.
- ktrace: inheritance at fork always (the worst case), `KTROP_CLEAR`/`CLEARFILE` not modelled, every trace file readable by every process that named it, and openable by every process (`KtrOpen`). Files are names: hard links, renames, and a file reached by two names are not modelled (the kernel compares vnodes). A process holds at most one trace file among 0-2, separate from its one other descriptor (`fdk`); a trace file held at 3 or above is not modelled (it is closed at entry). The trace files any process writes other than ktrace (core dumps, logs) are not modelled.
- Not modelled from stage1-gk: decisions GK and GM (mounts, `/` immutable).
- TLC with two workers does not always print the same shortest trace or the same state count for a violated check (it stops at the first violation found); the traces under X6-entry and X6-file below are from the stage1-gc runs, and the stage1-gn runs show the same kind with host root p3 setting the trace (`tlc/X6-entry.out`: ForkCheck(p2), KtraceStart(p1,p1,"fA"), ExecCheck(p1), KtraceStart(p3,p2,"fA"), ExecCommit(p1); `tlc/X6-file.out`: ForkCheck(p2), ExecCheck(p1), ExecCommit(p1), KtraceStart(p1,p1,"fA"), KtraceStart(p3,p2,"fA")).
- System processes, `PTRACE_FORK`, `PT_TRACE_ME`, detach, vfork are not modelled; locks only as the check/commit splits.
- Set-ID programs: one owner (ID 0) and groups 0 and 2. A file system mounted `nosuid`, and a descriptor table shared between processes (the other case of `proc_cansugid()`), are not modelled; both make the kernel ignore set-ID bits where the model honours them.
- From the reading of 2026-12-13, left as they are, the model allowing more than the kernel in both: at a fork the kernel counts the child twice for a moment (itself, and the parent's count of forks in flight), which can only refuse a fork the model allows; a descriptor marked close-on-fork is copied to the child in the model.
- **A process with SIGKILL pending starts no call in the model** (`CanStart`). In the kernel a thread can still begin one before the signal is taken: here the model allows less than the kernel, the direction that hides runs. Tried on 2026-12-13, not kept in the model: with `~pr[p].killed` taken out of `CanStart`, so that a killed process may start any number of calls (more than the kernel allows), 29 checks were run again (G-unique, M1, P2-pending, P2-seq, P2-thread, P3, P5, P5-orphan, P5rest, P6, P6-renew, P7, P7L-room, P7L-two, P8-exec, P8-fork, P8b-exec, P8b-fork, P8b-thread, X1, X2, X4, X5-fd, X5-sess, X5-tty, X5-tty-check, X5-tty-sess, X6-kept, X6-ktrace). 28 find no error, as before; 23 of them search exactly the states they did, and five a few more (P5-orphan 176 for 165; X5-fd, X5-tty and X5-tty-check 588,552 for 588,384; X5-tty-sess 2,558,376 for 2,557,956): the change adds steps, mostly between states that were there already. The one that is violated is the liveness check P7L-room (KillEnds): a killed process of the cell execs again and again and so never exits. That is the change's doing, not the kernel's: there the signal is taken when the call returns. The outputs are not in the repository; the change is the one line named here.

## NOT RUN, or stopped

- **Broad is finished** (2026-12-14, the table above): no error in any run of at most twelve steps with three process slots and two cells. What it does not say: nothing about longer runs or more processes; Fd and Ktrace are not in it (their checks are X5 and X6); and tLC keeps a 64-bit fingerprint of each state and not the state, and gives its own estimate of the chance that two states shared one, so that a state was not searched: 0.063 as calculated from the counts, 0.0041 from the fingerprints it saw. The last new state was found at 15:25 UTC, four hours ten minutes before the end; the rest of the time went on the queue of the last level, whose successors are beyond the bound. Its earlier runs follow, each stopped.
- **Broad on the corrected model, the first try** (2026-12-13, 6 workers, 8 GB heap, no time limit) was stopped with every other job when the maintainer needed the machine, 2 hours 50 minutes in: level 12 (the bound), 119,255,212 distinct states, 69,918,511 left on the queue, about 160 new states a minute, no violation. Its output is not in `tlc/`.
- **Broad on the model before the corrections of 2026-12-13** (`tlc/Broad-20261212-stopped.out`) was stopped for time at two hours, in level 12 (the bound) with 111,180,517 distinct states and no violation; TLC did not print its own end, so that run did not finish, though it found no new state in its last five minutes. It ran with `TLC_STATES` on disk, 4 workers and a 6 GB heap. A run before it the same day ended when its state files filled the disk, at 46,255,374 distinct states in level 11, no violation. The run of the stage1-gc model was stopped at 10 minutes in level 10 with 7,455,319 distinct states.
- The stage1-gb broad runs are kept as evidence: `tlc/Broad-capadd-old.out` (CapAdd violated, depth 5); `tlc/Broad-rest-old-killed.out` (exit status 137 about 4 minutes in, level 9, 4,459,053 distinct; cause not shown in the output); `tlc/Broad-rest-old-stopped.out` (stopped at 10 minutes, level 10, 9,307,291 distinct).
- No check of the same-file setter case read from the code (under X6-entry) on its own. Since GL it is closed when p keeps the file among 0-2 at entry, and open otherwise (the path route).
- `KtrFile` is in no check but X6-kept, X6-path and M17; X6-inherit, X6-entry, X6-file run without it, as before.
- Until 2026-12-13 nothing ran on the PukaraBSD image; since then `replay/` does (above). No check with more than 4 slots or 3 cells.
