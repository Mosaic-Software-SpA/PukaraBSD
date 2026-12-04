# R12: a TLA+ model of the cell rules: results

Trial `pol2-r12-tla`, branch `trial/pol2-r12-tla`; test plan `test-plan.md` (committed before the model, `2f5c4e0`). The model is `CellModel.tla`; `MC.tla` holds the processes each check starts with; `cfg/NAME.cfg` is one check; `tlc/NAME.out` is TLC's complete output for it; `run-tlc.sh` runs one check.

## How it was checked

- TLC from `tla2tools.jar` v1.8.0 (SHA-256 `71c10e61…aae7`, as in the test plan; TLC reports `Version 2026.12.01.201816 (rev: faafd17)`), breadth-first, 2 workers. TLC itself ran, so no substitute checker was needed.
- The jar is a download, so it never ran on the host: `run-tlc.sh` starts it in a container (image `postgres:17`, used only for its Debian userland) with `--network none --read-only --cap-drop ALL --security-opt no-new-privileges`, as user 65534, with the model and the jar mounted read-only, the host's OpenJDK 21 mounted read-only as the JVM, and a tmpfs for TLC's state files.
- Deadlock is not checked (`-deadlock`): a small configuration may legitimately stop.
- Every check was run again on the final model; `tlc/` holds those runs, plus the first two P7L-room runs and the stopped broad run, kept as evidence. With two workers, a violated run reports a different count of states found before it stopped from one run to the next; the traces are the same.

## Verdicts

"Verdict" is TLC's answer. "Test" is the test plan's criterion: PASS when the checker's verdict is the one the code predicts and every counterexample maps to the kernel code, or when a disagreement was investigated and resolved with the reason written down.

| ID | Property | Check (`cfg/`) | Verdict | States (distinct) or trace | Test |
|---|---|---|---|---|---|
| P1 | Containment | P3, P6, P5rest, Broad | HOLDS | 1294; 1984; 1548; Broad below | PASS |
| P2 | Inheritance | P6, P8-control, Broad | HOLDS | 1984; 3 | PASS |
| P3 | No root, any interleaving of exec's check and commit with SetNext and SetCred by another thread | P3 | HOLDS | 1294, depth 9 | PASS |
| P4 | Authority (stated on the state changed: a next cell named, a cell added to `dying`, the cap changed, only with a privileged process there) | P3, P6, P5rest, P8b-lower, Broad | HOLDS | as listed | PASS |
| P5 | Visibility: kill, attach, memory, ktrace, kern.proc | P5rest | HOLDS | 1548, depth 10 | PASS |
| P5 | Visibility: continue, step, kill, detach and state requests of a tracer | P5 | **VIOLATED** | trace of 8 states | PASS (expected) |
| P6 | Dying is final (`dying` only grows; every live process of a dying cell has SIGKILL pending) | P6, Broad | HOLDS | 1984, depth 12 | PASS |
| P7 | Kill ends, safety form (a cell with processes can still be killed) | P7 | **VIOLATED** | trace of 2 states | PASS (expected) |
| P7L | Kill ends, liveness, room in the table | P7L-room | HOLDS | 1338, depth 12 | PASS, after two corrections of the model's fairness (below) |
| P7L | Kill ends, liveness, the table can fill | P7L-full | **VIOLATED** | lasso of 3 states | PASS (expected) |
| P8 | Cap: no cell above the cap | P8-fork, P8-exec, P8-lower | **VIOLATED** (3 causes) | traces of 5, 3 and 2 states | PASS (expected) |
| P8 | Cap never rises | P8b-lower, P8-control, Broad | HOLDS | 2; 3 | PASS |
| P8 | Positive control: one thread forking in turn stops at the cap | P8-control | HOLDS | 3 | PASS |
| P8b | No step that adds to a cell leaves it above the cap | P8b-fork, P8b-exec / P8b-lower | **VIOLATED** / HOLDS | traces of 5 and 3 / 2 states | PASS (expected) |
| X1 | No privileged group (0, kmem) in a cell | X1 | **VIOLATED** | trace of 7 states | PASS (expected) |
| X2 | Threads of a cell within the cap | X2 | **VIOLATED** | trace of 2 states | PASS (expected) |
| X3 | Outside the cell, the same answer as an unused PID: kill, attach, kern.proc | X3-hold | HOLDS | 1 | PASS |
| X3 | the same for ktrace, F_SETOWN | X3-ktrace, X3-setown | **VIOLATED** | initial state | PASS (expected) |
| X3 | the same for ptrace continue/step/kill/detach/state, and memory and registers | X3-control, X3-mem | **VIOLATED** | initial state | PASS; not in the plan's expectation (finding 2) |
| X4 | No answer to a caller in a cell names a host process (getppid, kern.proc parent ID) | X4 | **VIOLATED** | trace of 3 states | PASS (expected) |
| M1 | Mutation: no `single_thread_set` before the check | M1 | P3 **VIOLATED** | trace of 4 states | PASS (the model sees the window) |
| M2 | Mutation: no `cell_fork_child` | M2 | P6 **VIOLATED** | trace of 4 states | PASS |
| M3 | Mutation: no dying test in `cell_exec_commit` | M3 | P6 **VIOLATED** | trace of 4 states | PASS |
| all | Every action together (3 slots, all nine actions), constraint depth 12 | Broad | no violation; stopped for size in level 9 | 3,672,984 distinct (25.8 million generated); every state within 8 steps checked | PASS as a bounded sweep; the complete run NOT RUN |

The spec says "A model in which the prototype keeps every invariant is wrong": this one finds every known limit the spec lists (concurrent forks and exec past the cap, the full dying table, the tracer), and a further existence oracle.

## Counterexamples, mapped to the kernel

Patch lines are lines of `patches/prototype/0101-cells-and-load-time-verification.patch`; other lines are OpenBSD 8.0 as the patch applies to it.

**P5, the tracer keeps control** (`tlc/P5.out`). Host root p1, host user p2.
1. `SetNext(p1, 1)`: `pukara_sysctl()` KERN_PUKARA_CELL (patch 910-929), p1 is privileged.
2. `SetGid(p1, 1000…)`, `SetGroups(p1, {1000})`: setresgid, setgroups as root.
3. `TraceAttach(p1, p2)`: `ptrace_ctrl()` PT_ATTACH; `cell_visible()` (patch 1312-1326) is true, as p1 is still in cell 0.
4. `SetUid(p1, 1000…)`, then `ExecCheck(p1)`: `single_thread_set()` (kern_exec.c:345), `cell_exec_allowed()` (patch 216-230) passes, no ID is 0.
5. `ExecCommit(p1)`: `cell_exec_commit()` (patch 231-240, 520-529): p1 is in cell 1 and is still p2's tracer.

Now `ControlAns(p1, p2) = OK` with p1 in cell 1 and p2 in cell 0. PT_CONTINUE, PT_STEP, PT_KILL, PT_DETACH reach `process_checktracestate()` only (sys_process.c:357), and the state requests the same through `ptrace_kstate()`; there is no cell test on that path. PT_CONTINUE and PT_STEP also set the target's program counter to the caller's address and deliver the caller's signal (sys_process.c:465-467), so the control kept is more than resuming: a tracer that attached as host root, and then entered a cell as an ordinary user, can redirect a root host process. Memory and registers stay refused (`process_checkioperm()`, patch 1327-1337; `VisMem` holds).

**P7 and P7L, the table fills** (`tlc/P7.out`, `tlc/P7L-full.out`). MaxDying is 1 here (64 in the kernel). `Kill(p1, c)`: `cell_kill()` (patch 532-553) adds c to `cell_dying`, which is never emptied; the next cell gets ENOSPC (patch 541-542) and nothing is signalled. In P7L-full host root kills cell 2 first, then cell 1 can never be killed: the lasso stutters with p2 alive in cell 1, which even strong fairness on Kill cannot fix, as the kill is never possible again.

**P8, the cap passed** (`tlc/P8-fork.out`, `P8-exec.out`, `P8-lower.out`; cap 2, 1 and 2).
- Concurrent forks: p1 in cell 1 with two threads. `ForkCheck` twice: `cell_fork_allowed()` (patch 438-455) counts 1 process twice, before `fork1` sleeps in `uvm_uarea_alloc()`, `pool_get(PR_WAITOK)` and `uvmspace_fork()` (kern_fork.c:395-407 and `process_new()` lines 221-282). Then `ForkCommit` twice: `process_new()` puts each child on `allprocess` (kern_fork.c:300). Three processes, cap 2.
- Exec into a full cell: p2, a host process named for cell 1 (cap 1, p1 already there): `ExecCheck`, `ExecCommit`. `cell_exec_allowed()` tests IDs only and `cell_exec_commit()` assigns the cell without counting (patch 493-508, 520-529). Two processes, cap 1.
- Lowering: `LowerCap(p1, 1)` (patch 964-981) with two processes in the cell. This is the wording question the plan raised: no process is added (P8b holds on this check), so the spec's "No step leaves more than cap processes" is broken by the cap's own write; P8b is the statement the kernel can keep.

**X1, kmem in a cell** (`tlc/X1.out`). Host root: `SetNext(1)`, `setresgid(2, 2, 2)`, `setgroups({1000})`, `setresuid(1000…)`, exec. `cell_exec_allowed()` refuses group 0 only (patch 502-506); the process enters cell 1 with group kmem.

**X2, threads** (`tlc/X2.out`). `ThreadNew(p1)` in a cell at its cap of 1: `sys___tfork()` → `thread_fork()` (kern_fork.c:549-) checks only `fork_check_maxthread()` (line 561).

**X3, answers that show a host process exists** (`tlc/X3-*.out`, the initial state: p1 in cell 1, p2 a host user, p3 host root). For p1 asking about p2, an unused PID gives ESRCH, but:
- ktrace: EPERM, from `ktrops()` → `ktrcanset()` false (patch 292-302) → `error = EPERM` (kern_ktrace.c:523).
- F_SETOWN: EPERM (patch 1161-1173).
- PT_CONTINUE, PT_STEP, PT_KILL, PT_DETACH and the state requests: EPERM (not traced) or EBUSY (traced by another), from `process_checktracestate()` (sys_process.c:357), reached after `process_tprfind()` finds the host process.
- Memory and registers (PT_READ_*, PT_WRITE_*, PT_IO, PT_GETREGS and the rest of `ptrace_ustate()`): the same EPERM or EBUSY, because `process_checktracestate()` (sys_process.c:656) runs before `process_checkioperm()`, where the patch's ESRCH is.
kill, attach and kern.proc answer as for an unused PID (`X3-hold`).

**X4, a cell process names its host parent** (`tlc/X4.out`). p2, a child of host root p1 named for cell 1, execs into it. `getppid()` (kern_prot.c:83) returns p1's PID, and so does the parent ID of p2's own `kern.proc` entry (`FILL_KPROC`, sys/sysctl.h:650), which the cell may list.

**M1** (`tlc/M1.out`). Host root with two threads: `ExecCheck` while the next cell is 0, so `cell_exec_allowed()` tests nothing; the other thread's `SetNext(1)`; `ExecCommit` puts a root process into cell 1. In the kernel, `single_thread_set()` (kern_exec.c:345) parks the other thread first, which is why P3 holds.

**M2** (`tlc/M2.out`). `ForkCheck(p2)` in cell 1; `Kill(p1, 1)` while fork sleeps; `ForkCommit`: the child is in a dying cell without SIGKILL. `cell_fork_child()` (patch 265-279, 466-473) is what prevents it.

**M3** (`tlc/M3.out`). `ExecCheck(p3)`, a host process named for cell 1; `Kill(p1, 1)`; `ExecCommit`: p3 enters the dying cell without SIGKILL. The dying test in `cell_exec_commit()` (patch 525-526) is what prevents it.

## What the checking changed

- **P7L, the model's fairness, twice.** The first run (`tlc/P7L-room-firstrun.out`) reported a violation with room in the table. Its lasso was host root exec'ing for ever while a killed process's exec never finished: weak fairness had been stated on "some process commits its exec", which host root's own execs satisfied. The kernel gives every thread its turn, so fairness is now per process. The second run (`tlc/P7L-room-secondrun.out`) found host root's Kill enabled only between its own execs, so weak fairness could put it off for ever; the spec's "repeated" means host root keeps trying, so Kill is now strongly fair. The third run holds. The expectation stood; the model was wrong both times, about fairness, not about the kernel.
- **X3 found more than the plan expected.** The plan expected ktrace; the model also gives F_SETOWN (already in the spec's known limits) and every ptrace request except attach (not in the spec). The spec's table says "ptrace(2) attach, memory, registers: ESRCH": for memory and registers that holds only when the caller already traces the target.
- **Changes to the plan's design**, made while writing the model: signals, the tracer's control requests, ktrace, F_SETOWN, kern.proc and getppid are modelled as answers that change no state (except the SIGKILLs of the cell code), so P5, X3 and X4 are state invariants over those answers, which is equivalent for operations without effect; SetCred is setresuid, setresgid and setgroups under OpenBSD's rules over small ID sets; each check starts from a state reachable from one host root process (`MC.tla` names the steps); P4 is stated on the state it changes; a positive control (P8-control) and a bounded run of everything together (Broad) were added.

## Findings for the spec and the next prototype

1. **The tracer keeps more than "continue, step, kill, detach, state"**: PT_CONTINUE and PT_STEP set the program counter and deliver a chosen signal (sys_process.c:465-467). Rule 9's limit should say so.
2. **A third existence oracle**: every ptrace request except attach answers EPERM or EBUSY for a host process the caller does not trace (`process_checktracestate()` before the cell test). The spec's "Two answers show that a process exists" should list it, and its table should be corrected for memory and registers. A test in `cells-test.sh` (PT_CONTINUE and PT_IO on a host PID versus an unused PID, from a cell) would confirm it on the image; this trial read it from the code and the model, and did not run it.
3. **The cap is broken three ways** (concurrent forks, exec into a cell, threads), and the spec's sentence for it is broken by LowerCap itself; P8b is the form to keep.
4. **The dying table**: P7 and P7L-full show the kill switch running out, as the spec's known limits say.

## Abstractions, and why they do not hide a counterexample

- PIDs are not reused and zombies are not modelled: a dead slot answers like an unused PID. Zombies answer ESRCH from a cell too (spec table), so nothing is lost for X3.
- Credentials belong to the process; OpenBSD keeps a per-thread copy refreshed at system call entry. A stale copy could only differ from the process's credentials by a change another thread made, and an unprivileged thread can only pick among IDs already present, so no ID 0 appears that the copy lacks.
- A fork or exec that fails after its check returns to a state that is reachable without the check (the only thing a check changes is the in-flight mark), so such failures are left out.
- Sessions, process groups, terminals, kqueue, descriptors and System V IPC are not modelled; the spec lists them as not separated by the prototype, or checks them in ways that do not change the cell state.
- System processes are not modelled. From reading `ptrace_ctrl()`: the patch's attach test comes after OpenBSD's "(2) system process → EPERM", so attach on a kernel thread's PID from a cell answers EPERM, not ESRCH (a minor oracle, not checked by TLC).

## What could not be checked

- Sizes beyond the small configurations (decision BT accepted this). The run of everything together was stopped in level 9: every state within 8 steps of its start was checked (3.7 million distinct states), not more.
- Interleavings finer than the check/commit splits (locks, the scheduler beyond fairness) and memory ordering of the unlocked `ps_cell` reads.
- Nothing here ran on the PukaraBSD image; the answers are the code's as read.

## NOT RUN

- The complete run of every action together to depth 12 (or 10): stopped for size, in level 9 after 3 minutes and 3.7 million distinct states, with no violation (`tlc/Broad-depth12-stopped.out`). It needs TLC's state files on disk (`TLC_STATES=DIR run-tlc.sh ...`) and an estimated 20 minutes or more.
- Any check on the PukaraBSD image: findings 1 and 2 (the program counter set by PT_CONTINUE, the ptrace existence oracle) come from the code and the model only. This part of the session started no guest.
- A substitute checker in Python: not needed, as TLC ran.

## The process items of R12, for this session (draft)

Specifications before code: each trial branch of this session (`pol2-r10-interim-keys`, `pol2-r10-wait`, `pol2-r12-tla`) began with a committed test plan before any implementation (`3a12d63`, `d8d9d2c`, `2f5c4e0`), and the model was written from the spec and the patch before TLC was run; but the R10 prototype (approval verifier, internal release class) is specified only by its test plan's "Design under test" section and its header comments, not by a document under `docs/specs/`, so "specifications before code" was kept for tests more than for interfaces. Independent review: nobody independent reviewed any code or model inside this session; the orchestrator's check after the session is the only review, so AZ was not met. The boot test as gate: the model needs no boot. R10 boot gate: the image of option 1 was not put through the alpha's boot test (`boot-test.sh`); its gates were `make-image.py`'s own checks (medium, unattended install, first boot, the tamper refusal, four class refusals, all PASS) and option 1's tests A0 and B1 on the booted image. The full boot test was left out to stay inside the test plan within the budget, so this session did not keep the "boot test as gate" item for that image.
