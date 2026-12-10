# Cell interface

Draft written during the alpha pass on 2026-12-02 and revised the same day for the kernel prototype as its review changed it; revised on 2026-12-10 for stage 1 (decisions CI and CR); not yet reviewed under decision Z. The machine-checked model decision BT asks for was written against the earlier prototype and has not been run against these rules. It describes what the prototype does and what the design still needs.

Sources: `patches/prototype/0101-cells-and-load-time-verification.patch` after its review fixes (commit `8e219d7`), `prototype/kernel-tools/pukara-kctl.c` and `prototype/kernel-tools/cells-test.sh` as of commit `d48b5b1`, decisions E, R, S, T, AO and BT ([decision list](../plans/README.md)), [plan 04](../plans/04-process-credentials-sandboxing.md), [plan 26](../plans/26-ai-agent-safeguards.md), the [jails exploration](../research/jails-exploration.md) and findings 17 and 24 to 28 of the [second audit](../plans/second-audit.md). File and function names below refer to the OpenBSD 8.0 kernel with the patch applied. The kernel booted on 2026-12-02, and `cells-test.sh` passed its 37 checks on it with load-time verification off and again in `enforce` mode (commits `501860c`, `d48b5b1`). For stage 1 the sources are the patch, the tool and the test as of commit `699188e`: on 2026-12-10 the boot test passed all 19 of its steps on an image built from that commit, with `cells-test.sh` passing 77 checks in `enforce` mode and reporting 4 as untested (run log `boot-test-20261210T021521Z.txt`). Where a rule has no test, this draft describes the code only.

## Purpose
Decision AO names "the cell system calls" as one of six interfaces to specify before code. This is that interface: how a process enters a cell, what it can learn about cells, how a cell is destroyed and capped, and which rules the kernel keeps on the label (decision S). Resource accounting (decision T) is a separate interface; only the one process cap the prototype has is described here. Load-time verification shares the prototype's sysctl node and has its own draft, [load-time-verification-list.md](load-time-verification-list.md).

## Terms
- **Cell.** A number carried by each process (`ps_cell` in `struct process`). The kernel keeps the rules below for every process with the same non-zero number.
- **Host context.** Cell 0: every process outside a cell, `init` and the kernel's own processes included.
- **Next cell.** `ps_cellnext`: the cell a host process enters at its next successful exec. It has no effect until then.
- **Dying cell.** A cell that has been killed. Fork in it fails, no process may name it as its next cell, and a process that joins it anyway gets `SIGKILL` before it runs (rule 12). The prototype never takes a cell off this list before reboot, so a killed number is never used again.
- **Host root.** A process in cell 0 whose effective user ID is 0.
- **Outside the caller's cell.** For a caller in a cell, any process with another cell number, host processes included. For a caller in the host, none (`cell_visible()`).

## System calls or sysctl
The design asks for system calls. The prototype uses `sysctl(2)` under a new node `kern.pukara` instead. OpenBSD's `pinsyscalls(2)` accepts a system call only from the stub that libc registered for it, so a new system call needs libc rebuilt, and the alpha rebuilds only the kernel (alpha plan, answer 1). Which form the real interface takes is open question 1.

## The interface in the prototype
`kern.pukara` is `KERN_PUKARA`, number 92 under `CTL_KERN` (`sys/sys/sysctl.h`). Its children have numbers only (`sys/sys/pukara.h`); `sysctl(8)` has no names for them, so `pukara-kctl` uses the numbers. All are handled in `pukara_sysctl()` in `sys/kern/kern_pukara.c`. Numbers 5 to 8 are load-time verification and are left out here.

"Privileged" below means user ID 0 in cell 0: `sys_sysctl()` asks `suser()` for every write to any sysctl, `suser()` fails in a cell (rule 6), and `pukara_privileged()` tests both again. A pledged process cannot use `kern.pukara` at all, for reading either: `pledge_sysctl()` in `kern_pledge.c` has no entry for it, so the call kills the process with `SIGABRT`, or fails with `ENOSYS` if the process pledged `error`. A program started with `pukara-kctl cell-exec -p` cannot learn its own cell.

| Number, name | Type | Read | Write | What a write does | Errors |
|---|---|---|---|---|---|
| 1 `KERN_PUKARA_CELL` | int | Any process: its own `ps_cell`, never `ps_cellnext` | Privileged | Sets the caller's own `ps_cellnext` to the value; 0 clears it. No other process is touched | `EPERM` not privileged; `EINVAL` below 0, or not the size of an int; `EBUSY` the cell is dying; `ENOTDIR` extra name parts |
| 2 `KERN_PUKARA_CELLOF`.pid | int | Any process: the cell of that process, unless it is outside the caller's cell | Never | | `ESRCH` no such process, or outside the caller's cell; `EPERM` on any write; `ENOTDIR` no process ID, or extra name parts |
| 3 `KERN_PUKARA_CELLKILL` | int, write; the old value is the number of processes signalled | Not without a write (`EINVAL`) | Privileged | Adds the cell to the dying table if it is not there (the table grows as needed), then sends `SIGKILL` to every process with that `ps_cell` (`cell_kill()`). Repeat until it reports 0 | `EINVAL` value 0 or below; `ENOMEM` no memory to make the table larger: every process of the cell is signalled all the same, but the cell is not closed, so the kill must be repeated; `EPERM` not privileged |
| 4 `KERN_PUKARA_CELLMAXPROC` | int | Any process | Privileged | Sets the one cap, the same for every cell: the most threads a cell holds (a process has at least one). Taken if the value is at least 1 and not above the current cap. Boot value 256, a number that comes from no test | `EINVAL` below 1 or above the current cap; `EPERM` not privileged |

Any other number gives `EOPNOTSUPP`; `kern.pukara` with no number gives `EINVAL`.

**How a process enters a cell** (`cell_exec()` in `pukara-kctl.c`). Host root runs `pukara-kctl cell-exec [-d dir] [-p promises] cell uid gid command [arg ...]`, with IDs from 1 and an absolute path for the command. The tool checks that it is in cell 0, starts a session of its own (forking once if it leads a process group), writes the cell number to `KERN_PUKARA_CELL`, gives up root for good (`setgroups` with that one group, `setresgid`, `setresuid`, then checks that `setuid(0)` fails), optionally sets a pledge ceiling with `pledge(NULL, promises)`, changes to `dir`, closes every descriptor above 2, and calls `execve` with a fixed environment (`PATH`, `HOME=/`, `TERM=dumb`). The label takes effect at that exec (`cell_exec_commit()`). If any step fails nothing runs (decision R, fail closed). The kernel too refuses ID 0 (rule 4); the session, the single group, the closed descriptors and the environment are the tool's work alone. `cell-exec-unchecked cell uid gid[,group ...] command`, for tests only, sets exactly the IDs given, 0 included, so that the kernel's own refusal can be seen.

## Rules
Each rule is meant to be tested. "Where" is the function that enforces it. "Test" says whether `cells-test.sh` checks the kernel rule itself.

1. **A process never leaves its cell.** Once `ps_cell` is not 0 it never changes, and a process in a cell cannot set or clear a next cell. Where: `cell_exec_commit()` assigns `ps_cell` only while it is 0; every write to `kern.pukara` from a cell fails with `EPERM` (rule 7). Test: no; the inner `pukara-kctl` refuses on its own before it reaches the kernel.
2. **A child is in its parent's cell**, and inherits its next cell too. Where: `process_new()` in `kern_fork.c` copies the block of `struct process` from `ps_startcopy` to `ps_endcopy`; the patch places both fields inside it (`sys/sys/proc.h`). No code names the fields, so a reordering upstream would break this silently. Test: yes, for the cell.
3. **The cell changes only at a successful exec, from 0 to the next cell**, and every successful exec clears the next cell. Where: `cell_exec_commit()`, called in `sys_execve()` after the point where exec can no longer fail. Test: yes, for entering.
4. **No process in a cell has user ID 0, or a group below 1000** (decision CI). An exec in or into a cell fails with `EPERM` while the real, effective or saved user ID is 0, or the real, effective or saved group ID or any supplementary group is below `PUKARA_CELL_MINGID` (1000): the groups below that are the system's own (`wheel`, `operator`, `kmem`, the daemons' groups), and files and devices trust them. The test is made once the process has one thread, so no other thread can name a cell between the test and the commit. Where: `cell_exec_allowed()` in `sys_execve()`, after `single_thread_set()`. Rules 5 and 6 stop a process in a cell from gaining such an ID later. The kernel logs each refusal (`cell: refused exec into cell N by NAME[PID] uid U: ...`), at most 10 lines a second, and then says how many it left out. Test: yes, with `cell-exec-unchecked`, for user ID 0, for group 0 and for groups below 1000 as the group and as a supplementary group, with the log line; not for a process whose only such ID is the real or the saved one.
5. **Set-user-ID and set-group-ID bits are ignored** by an exec in or into a cell. Where: `check_exec()` in `kern_exec.c`, on `cell_after_exec()`; this also covers the interpreter of a `#!` script, which goes through `check_exec()` again. Under a pledge ceiling OpenBSD refuses a set-ID file first (`EACCES`). Test: yes.
6. **`suser()` fails in a cell**, whatever the user ID. Where: `suser()` in `kern_prot.c`. Test: none is possible while rule 4 holds, as no process in a cell has user ID 0.
7. **Only host root changes cell state** (rules 1, 12, 14). Where: `sys_sysctl()` and `pukara_privileged()`. Test: no; the test runs `cell-kill` and `vexec-mode` in a cell as an ordinary user and, as their control, outside every cell, where OpenBSD refuses that user too, so it prints them as `untested:`.
8. **Signals stop at the boundary.** A process outside the caller's cell cannot be signalled and does not exist for `kill(2)`. Where: `sys_kill()` and `cansignal()` in `kern_sig.c`, through `cell_visible()`. Test: yes, including that `kill` of a host process gives the same answer as for a process ID not in use.
9. **Tracing stops at the boundary.** Every `ptrace(2)` request about a process outside the caller's cell fails with `ESRCH`, before any other test of the request (so a wrong signal number, or a process that is not traced, gives the same answer as a process ID that is not in use); so does `ktrace(2)`, for a process and for a process group with no member in the caller's cell. Where: `ptrace_ctrl()`, `process_checktracestate()` and `process_checkioperm()` in `sys_process.c`, `doktrace()` in `kern_ktrace.c`. No process carries a hold on another over the boundary, because a process that traces one does not enter a cell (rule 16). Test: yes: attach (with `kern.global_ptrace` set to 1 for the check); seven requests (continue, detach, read memory, state, continue with a bad signal, `SIGIO` owner, `ktrace`) about a host process and about a process of another cell, whose answers must be those for an unused process ID, with the control that outside a cell they differ.
10. **A process outside the caller's cell does not exist for it**, in the interfaces below. Test: yes for `kill`, `kern.proc` (through `ps`), `KERN_PUKARA_CELLOF`, the `ptrace` requests of rule 9, `ktrace` and the `SIGIO` owner of one process; no for the others.
11. **The host sees every cell.** Where: `cell_visible()` is true for a caller in cell 0. Test: yes.
12. **A destroyed cell stays destroyed** until reboot. Fork in it fails with `EAGAIN`, and it cannot be named as a next cell (`EBUSY`). A child that fork made while the kill ran gets `SIGKILL` before it runs one instruction (`cell_fork_child()`). A host process that named the cell before the kill still enters it at its next exec, so that it is counted and seen there, and gets `SIGKILL` before the new program runs (`cell_exec_commit()`). Where: also `cell_fork_allowed()`, the `KERN_PUKARA_CELL` write, the `cell_dying` table. Test: yes, for naming; not the two `SIGKILL` paths.
13. **Killing a cell ends.** Every process in it receives `SIGKILL`; with rule 12 no new process runs there, so repeated kills reach an empty cell. The dying table grows as cells are killed (four bytes for each cell ever killed, kept until reboot), so the kill switch does not run out (decision CR). Only if the kernel has no memory for a larger table does a kill answer `ENOMEM`; it has signalled every process of the cell even then. Where: `cell_kill()`, `cell_dying_add()`. Test: yes, against a fork loop, and 70 cells killed one after another, each of which then refuses entry; not the `ENOMEM` path.
14. **The cap only goes down.** A lower cap removes nothing from a cell that holds more: such a cell takes nothing new until it has shrunk below the cap (rule 15). Where: the `KERN_PUKARA_CELLMAXPROC` write. Test: no.
15. **Nothing is added to a cell that holds the cap** (decision CR). The cap counts threads. A fork, the making of a thread (`__tfork(2)`) and the exec that enters the cell each fail with `EAGAIN` when the cell's threads, those being made and the processes entering at that moment reach the cap. Where: `cell_fork_allowed()`, called from `fork1()` and `thread_fork()` at the last point where they can still fail; what it allows is counted in `ps_cellpending` from then until the child or thread is on the lists, so others running at the same time see it. `cell_exec_allowed()` for the entry, counting others that are entering (`cell_population()`); two that race for the last place may both be refused, never both let in. Test: yes: a process is refused its thread at the cap (and outside a cell makes all of them); four fork loops at once fill a cell to exactly the cap in every one of 20 samples; a full cell refuses entry, with its log line.
16. **A process enters a cell alone** (decision CR). The exec that enters a cell fails with `EPERM`, and is logged, while the process has a child, or once was the parent of a process that another process now traces (`ps_orphans`). A process that traces another is that one's parent for as long as it traces, so a tracer does not enter; nor does a process that would wait for, or be told of the end of, a process on the host. This is wider than the fault it closes (a tracer that kept its hold): a launcher must enter a cell from a process without children. Where: `cell_exec_allowed()`. Test: yes, with `cell-exec-holding`, once with a child and once with a traced process, and the log line.
17. **A process in a cell is not told of a parent outside** (decision CR). `getppid(2)`, and the parent's ID in a `kern.proc` entry, are 0 for a parent outside the caller's cell; the ID of `init` is given as it is. Where: `cell_ppid()`, from `sys_getppid()` and `fill_kproc()`. Test: yes: the first process of a cell reads 0, `ps` shows the same, and its child reads its real parent; the control outside a cell reads the parent's ID.

### What a process outside the caller's cell sees

| Interface | Answer | Where |
|---|---|---|
| `kill(2)` of one process ID, zombies included | `ESRCH` | `sys_kill()` |
| `kill(2)` of a process group, or of -1 | the process is skipped; `ESRCH` if none is left | `cansignal()` |
| `getpgid(2)`, `getsid(2)` | `ESRCH` | `kern_prot.c` |
| `getpriority(2)`, `setpriority(2)` | one process: `ESRCH`; a process group or a user: the process is skipped | `kern_resource.c` |
| `ptrace(2)`, every request | `ESRCH`, before any other test | `ptrace_ctrl()`, `process_checktracestate()`, `process_checkioperm()` |
| `ktrace(2)` | `ESRCH`, for one process, or for a process group with no member in the caller's cell | `doktrace()`, `ktrcanset()` |
| `EVFILT_PROC` in `kqueue(2)` | `ESRCH` | `filt_procattach()` |
| `F_SETOWN` (`SIGIO`) on a socket, a pipe, or a device that uses `sigio_setown()` | `ESRCH`, for one process, or for a process group with no member in the caller's cell; `EPERM` for a process group with members inside and outside | `sigio_setown()`, `cell_pgrp_error()` |
| `kern.proc` | not listed | `sysctl_doproc()` |
| `kern.file` by process or by user | not listed | `sysctl_file()` |
| `kern.file` by file | from a cell nothing is listed, the caller's own files included | `sysctl_file()` |
| `kern.proc_args`, `kern.proc_cwd`, `kern.proc_vmmap`, `kern.proc_nobroadcastkill` | `ESRCH` | `kern_sysctl.c` |
| `KERN_PUKARA_CELLOF` | `ESRCH` | `pukara_sysctl()` |
| `getppid(2)`, and the parent in a `kern.proc` entry | 0, unless the parent is `init` | `cell_ppid()` |

Not checked, so only OpenBSD's own rules apply: `F_SETOWN` and `TIOCSPGRP` on a terminal, limited to the caller's controlling terminal and session; `setpgid(2)`, limited to the caller's session; the process group and session IDs in a `kern.proc` entry, which can name host processes; `kern.sysvipc_info`, which lists System V IPC objects with the process IDs that made or last used them.

## What the prototype does not separate yet
From the patch header, checked against the code (none of these has a cell check in the patched tree):
- **Descriptors** cross the boundary. One open at the exec that enters a cell stays open in it; `pukara-kctl` closes all but 0 to 2, which stay the launcher's. A descriptor passed over a Unix socket crosses either way; only a pledged process is refused a directory descriptor (`pledge_recvfd()`). Question 6.
- **System V IPC, POSIX shared memory, pseudo-terminals** are shared.
- **Sessions and terminals.** The kernel gives a cell neither. The session `pukara-kctl` starts leaves the cell without a controlling terminal or a process group shared with the launcher; a cell started another way can share them. Descriptors 0 to 2 are the launcher's, often a terminal. Decision R asks for a pseudo-terminal of its own (plan 26: "Own pseudo-terminal; inherited descriptors closed").
- **sysctl** reads are not separated beyond the table above. Writes are refused only because `suser()` fails.
- **The network**: pf has no cell match and the tool sets no routing domain.
- **Accounting** beyond the one process cap (decision T), which is one value for every cell.
- **Nesting**: there are no child cells.

## Invariants for the model (decision BT)
Written informally for the TLA+ model to start from. State: a set of processes, each with `cell`, `next`, three user IDs, three group IDs, supplementary groups, threads and a parent; a set `dying`; a number `cap`. Actions: Fork, Exec (split into its check and its commit, because the prototype checks and commits at different times), SetNext, SetUid, Kill, LowerCap, Exit, Signal, Trace, List.
- **Containment.** In every step, a process whose `cell` is not 0 has the same `cell` in the next state.
- **Inheritance.** A process made by Fork has its parent's `cell` and `next`.
- **No root.** No process with `cell` not 0 has a user or group ID 0, in any interleaving of Exec's check and commit with SetNext and SetUid by other threads of the same process.
- **Authority.** SetNext, Kill and LowerCap succeed only for a process with `cell` 0 and effective user ID 0.
- **Visibility.** Signal, Trace and List from p to q succeed only if `p.cell = 0` or `p.cell = q.cell`.
- **Dying is final.** `dying` only grows. A process that Fork or Exec's commit adds to a cell in `dying` is killed before it runs.
- **Kill ends** (liveness). If Kill on c succeeds and is repeated with fairness, eventually no process has `cell = c`.
- **Cap.** `cap` never rises. No step adds a thread or a process to a cell that holds `cap` threads or more (the model's P8b). LowerCap may leave a cell above `cap`; it then only shrinks.
- **Alone at entry.** Exec's commit moves a process into a cell only if it has no child and traces nothing.
- **No parent outside.** What a process with `cell` not 0 is told about its parent is 0, the ID of `init`, or a process of its own cell.
- **For later, with nesting (plan 04, plan 26):** a child cell's caps never exceed what its parent gave it; depth and number of children are bounded; Kill of c also empties every descendant of c.

The model was written (`docs/research/trials/r12-process/tla-cell-model/`) and found six faults in the prototype as it then was: kernel memory access carried into a cell, a tracer that kept its hold, the kill switch running out, the cap passed by concurrent forks and by an exec into a cell, threads not counted, and the parent's ID. Decision CR had them fixed before the patch is promoted; rules 4, 9, 13, 15, 16 and 17 are the fixes, and the invariants above are written for them. The model has not been run again against the rules as they are now.

## Known limits
Decisions of 2026-12-10 that touch this list: the cap counts threads and boots at 256 until measured (FY); entry needs a process without children (FZ); a parent outside is told as 0 (GA): each as built. The kernel is to allocate cell numbers and keep no table of killed ones (GB), and to start a session, close descriptors and clear `SIGIO` owners and `ktrace` at entry (FS): neither is built, so the limits they end are still listed.
- **The dying table only grows.** Four bytes for each cell ever killed, kept until reboot. Any positive number can be killed, used or not, so a host root process can make the table as large as it likes (question 4).
- **Joining is the same as creating.** Cell numbers are chosen by the caller, so host root can put a process into an existing cell by naming its number (question 2).
- **The cap is one number for every cell, and it counts threads.** Its boot value, 256, comes from no test; a program with many threads meets it sooner than one with many processes did. Lowering it removes nothing from a cell (rule 14).
- **Entry needs a process without children** (rule 16), which is more than the fault asked for.
- **One answer still shows that processes exist outside:** `F_SETOWN` for a process group with members inside and outside the caller's cell answers `EPERM`. `pukara-kctl` starts a session, so its cells share no process group with the host; a cell started another way can.
- **A pledged program cannot learn its cell**, and **the session and the closed descriptors are the launcher's work** (above).
- **Holds other than a trace go in with the process** (found by review, 2026-12-10; not fixed). Rule 16 stops a process that has a child or traces one. It does not stop one that, before the exec that enters the cell, registered `EVFILT_PROC` on a host process in a `kqueue` it keeps open (the check in `filt_procattach()` is made when the filter is attached; inside, the process still learns of that host process's exit and, with `NOTE_TRACK`, of its children's IDs), made a host process the `SIGIO` owner of a descriptor it keeps (`sigio_setown()` checks when the owner is set), or started `ktrace(2)` of a host process into a file it can read. Only the launcher can do these, and `pukara-kctl` does none and closes all descriptors but 0 to 2; like the session, it is the launcher's work until the kernel does it.
- **A cell started without a session of its own sees host IDs** (found by review; not fixed). Rule 17 hides the parent's ID only. `getsid(2)`, `getpgrp(2)`, `getpgid(0)`, the session, process group and terminal's process group in a `kern.proc` entry, and `TIOCGPGRP` and `TIOCGSID` on an inherited terminal answer with host process IDs when the process that entered kept the host's session or group. `pukara-kctl` starts a session before it enters, so its cells have none of this.
- **`ktrace` with `KTROP_CLEARFILE` tells a cell that a process outside it traces into a file** the cell can open: the answer is `EPERM` where it would be 0 (`doktrace()`; found by review; not fixed).
- **The tests miss rules 1, 6, 7 and 14, the `SIGKILL` paths of rule 12 and the `ENOMEM` path of rule 13.** Each check that something fails requires the refusal's own error, or the tool's own message where the tool refuses before the kernel, so a launcher that fails before exec fails it. The checks of rules 6 and 7 run their control, the same user and action outside every cell; as OpenBSD refuses that too, they print `untested:` and are not counted.
- **The broker prototype takes the cell as a name in the request** (`request` in `prototype/broker/src/server.rs`). Plan 26 says the requester is identified by its cell label, from the kernel, never by a name it supplies. Kernel cells are numbers; broker cells are names.

## Open questions
Options are listed recommended first.

**1. System calls or sysctl.**
1. **System calls, once libc is rebuilt as part of the release (recommended).** For: typed arguments; pledge can treat them on purpose instead of refusing the whole node; separate from sysctl's shared, unlocked handler. Against: libc and its `pinsyscalls` table change; the numbers are carried at each release merge.
2. **Keep `kern.pukara`.** For: kernel only; works today. Against: reads and writes share one handler; a pledged process cannot read its own cell; sysctl is a namespace the design wants to separate per cell.
3. **A control device with ioctls.** For: no libc change; access by file mode and `unveil`. Against: a new device and its permissions to get right; plan 26 avoids new device models elsewhere.

**2. How cell numbers are allocated and reused.** The prototype lets the caller name the number, and never reuses a killed one.
Decided on 2026-12-10 (decision GB): option 1 here and option 1 of question 4. Not built yet; the rules above describe the prototype, where the caller names the number.
1. **The kernel allocates each number from a 64-bit counter and never reuses one before reboot (recommended).** For: no joining by naming; logs, the broker and pf rules never confuse two cells; retirement costs nothing. Against: creation must return the number to the launcher.
2. **The caller names the number (the prototype).** For: simple. Against: joining is creating; two launchers can collide.
3. **Reuse a number once its cell is empty.** For: small numbers. Against: stale references in the broker, the log and pf point at a new cell.

**3. Who may create a cell.**
1. **Only the broker's create worker (decision BF), identified by something the kernel can check, for example a descriptor opened in early boot; later, a cell may create child cells within its bounds (recommended).** For: every cell is a counted, logged operation; no root daemon can make one. Against: the kernel needs a way to recognise the worker; nesting is new work.
2. **Any host root (the prototype).** For: nothing new. Against: every root daemon is a cell launcher.

**4. What happens to a dying cell's number.** The prototype's table had 64 places until stage 1; it now grows, and is never emptied.
1. **The cell is dead once its last process exits, and its number stays retired until reboot, with no fixed table (recommended, with 2.1).** For: rule 12 holds; the kill switch never runs out. Against: needs 2.1, or memory for every retired number.
2. **A table that only grows (the prototype; a fixed one of 64 until stage 1).** For: simple; the kill switch does not run out. Against: memory for every number ever killed, and host root can kill numbers without end.
3. **Free the number once the cell is empty.** Against: as 2.3.

**5. How the broker learns a caller's cell.**
1. **From the socket: the kernel records the connecting process's cell on a Unix socket connection, read like `getpeereid(2)` (recommended).** For: bound to the connection; no process-ID race; works for a pledged broker. Against: new code in the socket layer.
2. **One socket per cell, made by the launcher where only that cell can reach it** (as finding 16 does for VM cells with interfaces). For: no kernel change. Against: rests on file layout and permissions; one socket per cell.
3. **Process ID, then `KERN_PUKARA_CELLOF`.** For: works with the prototype. Against: the process ID can be reused between the two steps; the broker is pledged and cannot read `kern.pukara`.

**6. Descriptors across the boundary.** Plan 26 says descriptors do not cross a cell boundary except through the broker, and decision R's policy closes inherited descriptors; in the prototype only the launcher closes them, and passed descriptors cross either way.
1. **The kernel closes every descriptor but 0 to 2 at the exec that enters a cell, and refuses one passed from a cell to any process outside it; a host process may pass one in, which is the broker's way in (recommended).** For: holds whatever launched the cell; keeps "except through the broker". Against: checks where descriptors are sent and received (`unp_internalize()`, `unp_externalize()` in `uipc_usrreq.c`); 0 to 2 still come from the launcher; any host process, not only the broker, can pass one in.
2. **Refuse both ways; the broker hands over data, never descriptors.** For: the simplest rule. Against: the broker must copy what it would have passed, connections included.
3. **Leave it to the launcher and the pledge ceiling (the prototype).** For: no kernel change. Against: rests on every launcher; only a pledged process is refused anything, and only directory descriptors.

## What the design still needs
- The answers to the questions above, and a manual page.
- `ESRCH`, not `EPERM`, for `ktrace(2)`, `F_SETOWN` and attach to a kernel process across the boundary, and the lookups under "not checked" closed, so that rule 10 holds everywhere.
- A trace ended when the tracer enters a cell, or that exec refused.
- A session and a pseudo-terminal for every cell, whatever launched it (decision R).
- A cap that holds under concurrent forks and counts threads and exec into the cell; caps per cell on the cell tree, memory included (decision T, plan 04, finding 26).
- Every path in "not separated yet" closed or denied, each with a test: descriptor passing in both directions (plan 26), the namespaces of decision S.
- Nesting, bounded in depth and number, with kill acting on a subtree.
- pf and the audit log matching a cell (plan 26, controls 6 and 7).
- The file view of findings 17 and 25, and how a cell is attached to (finding 28).
- Tests that run the kernel's refusals as host root, not as an ordinary user, and tests of the two `SIGKILL` paths, the cap and the full dying table.
