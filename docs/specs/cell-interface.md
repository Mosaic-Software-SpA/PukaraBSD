# Cell interface

Draft written during the alpha pass on 2026-12-02, beside prototype code; not yet reviewed under decision Z, and without the machine-checked model decision BT asks for. It describes what the prototype does and what the design still needs.

Sources: `patches/prototype/0101-cells-and-load-time-verification.patch` (as committed), `prototype/kernel-tools/pukara-kctl.c`, `prototype/kernel-tools/cells-test.sh`, decisions E, R, S, T, AO and BT ([decision list](../plans/README.md)), [plan 04](../plans/04-process-credentials-sandboxing.md), [plan 26](../plans/26-ai-agent-safeguards.md), the [jails exploration](../research/jails-exploration.md) and findings 17 and 24 to 28 of the [second audit](../plans/second-audit.md). File and function names below refer to the OpenBSD 8.0 kernel with the patch applied.

## Purpose
Decision AO names "the cell system calls" as one of six interfaces to specify before code. This is that interface: how a process enters a cell, what it can learn about cells, how a cell is destroyed and capped, and which rules the kernel keeps on the label (decision S). Resource accounting (decision T) is a separate interface; only the one process cap the prototype has is described here. Load-time verification shares the prototype's sysctl node but is not part of this document.

## Terms
- **Cell.** A number carried by each process (`ps_cell` in `struct process`). The kernel keeps the rules below for every process with the same non-zero number.
- **Host context.** Cell 0: every process outside a cell, `init` and the kernel's own processes included.
- **Next cell.** `ps_cellnext`: the cell a host process enters at its next successful exec. It has no effect until then.
- **Dying cell.** A cell that has been killed. It gets no new process by fork, and no process may name it as its next cell. The prototype never takes a cell off this list before reboot.
- **Host root.** A process in cell 0 whose effective user ID is 0.

## System calls or sysctl
The design asks for system calls. The prototype uses `sysctl(2)` under a new node `kern.pukara` instead. OpenBSD's `pinsyscalls(2)` accepts a system call only from the stub that libc registered for it, so a new system call needs libc rebuilt, and the alpha rebuilds only the kernel (alpha plan, answer 1). Which form the real interface takes is open question 1.

## The interface in the prototype
`kern.pukara` is `KERN_PUKARA`, number 92 under `CTL_KERN` (`sys/sys/sysctl.h`). Its children have numbers only (`sys/sys/pukara.h`); `sysctl(8)` has no names for them, so `pukara-kctl` uses the numbers. All are handled in `pukara_sysctl()` in `sys/kern/kern_pukara.c`. Numbers 5 to 8 are load-time verification and are left out here.

"Privileged" below means `pukara_privileged()`: `suser()` succeeds and the caller is in cell 0. A pledged process cannot use `kern.pukara` at all, for reading either, because `pledge_sysctl()` in `kern_pledge.c` has no entry for it.

| Number, name | Type | Read | Write | What a write does | Errors |
|---|---|---|---|---|---|
| 1 `cell` | int | Any process: its own `ps_cell`, never `ps_cellnext` | Privileged | Sets the caller's own `ps_cellnext` to the value; 0 clears it. No other process is touched | `EPERM` not privileged; `EINVAL` value below 0 or not an int; `EBUSY` the cell is dying; `ENOTDIR` extra name parts |
| 2 `cellof.<pid>` | int | Any process: the cell of that process, if `cell_visible()` allows | Never | | `ESRCH` no such process, or not visible; `EPERM` on any write; `ENOTDIR` wrong name length |
| 3 `cellkill` | int, write; the old value is the number of processes signalled | Not without a write (`EINVAL`) | Privileged | Adds the cell to the dying list if it is not there, then sends `SIGKILL` to every process with that `ps_cell` (`cell_kill()`). Repeat until it reports 0 | `EINVAL` value 0 or below; `ENOSPC` the dying list holds 64 cells already; `EPERM` not privileged |
| 4 `cellmaxproc` | int | Any process | Privileged | Sets the one cap that applies to every cell, if the value is at least 1 and not above the current cap. Boot value 256 | `EINVAL` value below 1 or above the current cap |

Any other number gives `EOPNOTSUPP`; an empty name gives `EINVAL`.

**How a process enters a cell** (`cell_exec()` in `pukara-kctl.c`). Host root checks that it is in cell 0, writes the cell number to `kern.pukara.cell`, gives up root for good (`setgroups`, `setresgid`, `setresuid`, then checks that `setuid(0)` fails), optionally sets a pledge ceiling with `pledge(NULL, promises)`, closes every descriptor above 2, and calls `execve`. The label takes effect at that exec (`cell_exec_commit()`). If any step fails nothing runs (decision R, fail closed). The tool, not the kernel, refuses group ID 0, sets one group only and clears the environment.

## Rules
Each rule is meant to be tested. "Where" is the function that enforces it. "Test" says whether `cells-test.sh` checks the kernel rule itself.

1. **A process never leaves its cell.** Once `ps_cell` is not 0 it never changes. Where: `cell_exec_commit()` assigns `ps_cell` only while it is 0; `pukara_privileged()` refuses every write from a cell. Test: indirectly; the inner `pukara-kctl` refuses on its own before it reaches the kernel.
2. **A child is in its parent's cell**, and inherits its next cell too. Where: `process_new()` in `kern_fork.c` copies the block of `struct process` from `ps_startcopy` to `ps_endcopy`; the patch places both fields inside it (`sys/sys/proc.h`). No code names the fields, so a reordering upstream would break this silently. Test: yes.
3. **The cell changes only at a successful exec, from 0 to the next cell**, and the next cell is cleared by every successful exec. Where: `cell_exec_commit()`, called in `sys_execve()` after the point where exec can no longer fail. Test: yes.
4. **No process in a cell has user ID 0.** Exec in or into a cell fails with `EPERM` while the real, effective or saved user ID is 0. Where: `cell_exec_allowed()`, at the start of `sys_execve()`. Rule 6 stops a process in a cell from gaining ID 0 later. Test: no; the test only shows that the tool refuses ID 0. See the race under "Problems found".
5. **Set-user-ID and set-group-ID bits are ignored** by an exec in or into a cell. Where: `cell_exec_nosuid()` in `check_exec()`, `kern_exec.c`; this also covers the interpreter of a `#!` script, which goes through `check_exec()` again. Test: yes.
6. **`suser()` fails in a cell**, whatever the user ID. Where: `suser()` in `kern_prot.c`. Test: no; the test's privileged calls run as an ordinary user, who is refused outside a cell too.
7. **Only host root changes cell state** (rules 1, 12, 14). Where: `pukara_privileged()`. Test: as for rule 6.
8. **Signals stop at the boundary.** A process in a cell cannot signal a process outside it. Where: `cansignal()` in `kern_sig.c` via `cell_visible()`. `kill(2)` then gives `EPERM`, not `ESRCH`, so a cell can still learn that a process ID exists. Test: yes.
9. **Tracing stops at the boundary.** Where: `ptrace_ctrl()` (attach) and `process_checkioperm()` in `sys_process.c`, both `ESRCH`. Test: yes, for attach.
10. **The process list stops at the boundary.** Where: `sysctl_doproc()` in `kern_sysctl.c` skips processes `cell_visible()` refuses; `cellof` gives `ESRCH` for them. Test: yes. Other ways to list processes remain (next section).
11. **The host sees every cell.** Where: `cell_visible()` returns true when the caller is in cell 0. Test: yes.
12. **A destroyed cell stays destroyed** until reboot: it gets no new process by fork (`EAGAIN`) and cannot be named as a next cell (`EBUSY`). Where: `cell_fork_allowed()`, the `cell` write in `pukara_sysctl()`, the `cell_dying` table in `kern_pukara.c`. Test: yes, for naming. Not fully kept: see "Problems found".
13. **Killing a cell ends.** Every process in it receives `SIGKILL`; with rule 12 no new one appears, so repeated kills reach an empty cell. Where: `cell_kill()`. Test: yes, against a fork loop.
14. **The process cap only goes down.** Where: the `cellmaxproc` write in `pukara_sysctl()`. Test: no.
15. **Fork in a cell fails when the cell holds the cap.** `fork1()` returns `EAGAIN` when the number of processes with that cell is at the cap. Where: `cell_fork_allowed()`, called from `fork1()` for every fork that is not a kernel process. Threads are not counted (`__tfork` does not go through this check), and an exec into the cell does not check the cap. Test: no.

## What the prototype does not separate yet
From the patch header, checked against the code (none of these has a cell check in the patched tree):
- **Descriptors** cross the boundary over Unix sockets. Only a pledged process is refused a directory descriptor (`pledge_recvfd()`).
- **System V IPC, POSIX shared memory, pseudo-terminals** are shared. A cell started by `pukara-kctl` keeps the launcher's session and controlling terminal; it gets no terminal of its own, which decision R asks for.
- **sysctl** reads are not separated. Writes are refused only because `suser()` fails.
- **The network**: pf has no cell match and the tool sets no routing domain.
- **Accounting** beyond the one process cap (decision T), and no cap per cell.
- **Nesting**: there are no child cells.

Found while checking, not in the patch header. Each looks up a process or walks the process list with OpenBSD's ordinary rules only:
- `ktrace(2)` (`ktrcanset()` in `kern_ktrace.c`): a cell can trace a process of the same user ID in the host or in another cell, I/O included. FreeBSD SA-26:53 is in the same class.
- `kern.file` (`sysctl_file()`): lists the open files of every process, with process IDs and user IDs, so `fstat(1)` in a cell sees past rule 10.
- `kern.proc_args` (any process's arguments; environment for the same user ID) and `kern.proc_cwd` (same user ID).
- `getpriority(2)` and `setpriority(2)` (`kern_resource.c`): for a process, group or user; a cell can raise the nice value of same-user processes elsewhere.
- `getpgid(2)` and `getsid(2)` (`kern_prot.c`) answer for any process ID.
- `EVFILT_PROC` (`filt_procattach()` in `kern_event.c`): a cell can watch any process fork, exec and exit.
- `F_SETOWN` and `SIGIO` (`sigio_setown()`, `pgsigio()` in `kern_sig.c`): limited by session and user ID, not by cell.

## Invariants for the model (decision BT)
Written informally for the TLA+ model to start from. State: a set of processes, each with `cell`, `next`, three user IDs and a parent; a set `dying`; a number `cap`. Actions: Fork, Exec (split into its check and its commit, because the prototype checks and commits at different times), SetNext, SetUid, Kill, LowerCap, Exit, Signal, Trace, List.
- **Containment.** In every step, a process whose `cell` is not 0 has the same `cell` in the next state.
- **Inheritance.** A process made by Fork has its parent's `cell` and `next`.
- **No root.** No process with `cell` not 0 has any user ID 0, in any interleaving of Exec's check and commit with SetNext and SetUid by other threads of the same process.
- **Authority.** SetNext, Kill and LowerCap succeed only for a process with `cell` 0 and effective user ID 0.
- **Visibility.** Signal, Trace and List from p to q succeed only if `p.cell = 0` or `p.cell = q.cell`.
- **Dying is final.** `dying` only grows. No step adds a process to a cell in `dying`, by Fork or by Exec's commit.
- **Kill ends** (liveness). If Kill on c is repeated with fairness, eventually no process has `cell = c`.
- **Cap.** `cap` never rises. Fork in c succeeds only while fewer than `cap` processes have `cell = c`.
- **For later, with nesting (plan 04, plan 26):** a child cell's caps never exceed what its parent gave it; depth and number of children are bounded; Kill of c also empties every descendant of c.

The model should find the two gaps under "Problems found"; a model that passes the prototype's rules as written is wrong.

## Problems found in the prototype
- **A process can enter a dying cell.** `cell_exec_commit()` does not check the dying list. A host process that named cell c before c was killed (or a child that inherited that next cell) still enters c at its next exec, after the kill. Rule 12 is broken. The check belongs at the commit.
- **Root can end up in a cell.** `cell_exec_allowed()` runs at the start of `sys_execve()`, before `single_thread_set()`. In a multi-threaded host root process, one thread can start an exec with no next cell while another sets `kern.pukara.cell`; the commit then puts the process in the cell. `check_exec()` may also have seen no next cell, so set-user-ID bits apply. `vaccess()` in `vfs_subr.c` tests `cr_uid == 0` directly, not `suser()`, so such a process passes file permission checks. It needs a cooperating multi-threaded root launcher, but rule 4 should not rest on the launcher. The check and the commit belong after single-threading, with the next cell read once.
- **The kill switch runs out.** The dying list holds 64 cells and is never emptied. After 64 kills, `cellkill` fails with `ENOSPC` for any new cell until reboot. Any positive number can be killed, used or not, so a host root process can use up the list.
- **Joining is the same as creating.** Cell numbers are chosen by the caller, so host root can put a process into an existing cell by naming its number.
- **The tests miss rules 1, 4, 6 and 7.** The checks for them run as an ordinary user, who is refused outside a cell too, or stop in the tool before the kernel is asked.
- **The broker prototype takes the cell as a name in the request** (`request` in `prototype/broker/src/server.rs`). Plan 26 says the requester is identified by its cell label, from the kernel, never by a name it supplies. Kernel cells are numbers; broker cells are names.

## Open questions
Options are listed recommended first.

**1. System calls or sysctl.**
1. **System calls, once libc is rebuilt as part of the release (recommended).** For: typed arguments; pledge can treat them on purpose instead of refusing the whole node; separate from sysctl's shared, unlocked handler. Against: libc and its `pinsyscalls` table change; the numbers are carried at each release merge.
2. **Keep `kern.pukara`.** For: kernel only; works today. Against: reads and writes share one handler; a pledged process cannot read its own cell; sysctl is a namespace the design wants to separate per cell.
3. **A control device with ioctls.** For: no libc change; access by file mode and `unveil`. Against: a new device and its permissions to get right; plan 26 avoids new device models elsewhere.

**2. How cell numbers are allocated and reused.**
1. **The kernel allocates each number from a 64-bit counter and never reuses one before reboot (recommended).** For: no joining by naming; logs, the broker and pf rules never confuse two cells; retirement costs nothing. Against: creation must return the number to the launcher.
2. **The caller names the number (the prototype).** For: simple. Against: joining is creating; two launchers can collide.
3. **Reuse a number once its cell is empty.** For: small numbers. Against: stale references in the broker, the log and pf point at a new cell.

**3. Who may create a cell.**
1. **Only the broker's create worker (decision BF), identified by something the kernel can check, for example a descriptor opened in early boot; later, a cell may create child cells within its bounds (recommended).** For: every cell is a counted, logged operation; no root daemon can make one. Against: the kernel needs a way to recognise the worker; nesting is new work.
2. **Any host root (the prototype).** For: nothing new. Against: every root daemon is a cell launcher.

**4. What happens to a dying cell's number.**
1. **The cell is dead once its last process exits, and its number stays retired until reboot, with no fixed table (recommended, with 2.1).** For: rule 12 holds; the kill switch never runs out. Against: needs 2.1, or memory for every retired number.
2. **A fixed table (the prototype).** For: simple. Against: the kill switch fails after 64 kills.
3. **Free the number once the cell is empty.** Against: as 2.3.

**5. How the broker learns a caller's cell.**
1. **From the socket: the kernel records the connecting process's cell on a Unix socket connection, read like `getpeereid(2)` (recommended).** For: bound to the connection; no process-ID race; works for a pledged broker. Against: new code in the socket layer.
2. **One socket per cell, made by the launcher where only that cell can reach it** (as finding 16 does for VM cells with interfaces). For: no kernel change. Against: rests on file layout and permissions; one socket per cell.
3. **Process ID, then `cellof`.** For: works with the prototype. Against: the process ID can be reused between the two steps; the broker is pledged and cannot read `kern.pukara`.

## What the design still needs
- The answers to the questions above, and a manual page.
- Rule 4's check and the commit at one point in exec, after single-threading; entry to a dying cell refused at the commit.
- Every path in "not separated yet" closed or denied, each with a test: descriptor passing across cells (plan 26), the namespaces of decision S, the process lookups listed.
- `kill(2)` answering `ESRCH` across the boundary, as tracing does.
- Caps per cell on the cell tree, threads and memory included (decision T, plan 04, finding 26).
- Nesting, bounded in depth and number, with kill acting on a subtree.
- pf and the audit log matching a cell (plan 26, controls 6 and 7).
- The file view of findings 17 and 25, and how a cell is attached to (finding 28).
- Tests that run the kernel's refusals as host root, not as an ordinary user.
