# The cell model played against the kernel

The model (`../CellModel.tla`) says what the kernel does. Until 2026-12-13 nothing tested that it does: the model was written by reading the kernel's source, and `../results.md` listed "the model against the code" as not done. This directory is that test. It takes runs of the model, makes the kernel take the same steps, and after every step asks the kernel everything the model has an answer to.

It is a test of the model, and through it of the kernel: a difference means one of the two is wrong, and somebody has to read the source to say which. The first time it ran it found six kinds of difference. Five were faults of the model and one a fault of the test; none was the kernel's (below).

## The pieces

| File | What it does |
|---|---|
| `Replay.tla` | The model with nothing added to its rules: it takes the runs a test can make from user land (below), names each step (`act`), and writes beside each state what the kernel must answer there (`obs`), worked out by the model's own definitions. |
| `cfg/NAME.cfg` | One starting state each. |
| `run-tlc.sh` | TLC in simulation mode: random runs of one configuration, written to files. As `../run-tlc.sh`: only in a container with no network. |
| `mkruns.py` | Those files to one line of JSON per state, and a count of what the runs hold. The count names six of the first eight answers: the `setresuid` and `setresgid` answers are in the JSON but not counted (the script is left as it ran: `gate/made-from.sha256` holds its hash). |
| `prototype/kernel-tools/cell-replay-agent.c` | One process of a run. It knows nothing of the model: it reads a request, makes one system call, answers `ok` or the error's name. |
| `prototype/kernel-tools/cell-replay.pl` | The test. One agent per process of the model; for each step the system call it stands for; after each step every answer of `obs`, asked of the kernel through the agents. A run ends at its first difference. |

The agent and the test are test tools. The rounds recorded below ran in single-user mode (securelevel 0, load-time verification off), as root outside every cell, on a system that does nothing else. Since decision GV the alpha image carries both among its tests, with a fixed file of runs, and the boot test plays them with the system up ("In the boot test", below).

## Which runs

The model splits fork, thread creation and exec into a check and a commit, and a kill into the signal and the death, because in the kernel other processes run in between. A test in user land cannot hold a process in the middle of a system call. So `Replay.tla` takes only the runs where a system call that has passed its check commits before anything else happens, and where a process with a SIGKILL pending dies before anything else happens. The runs where something comes in between are the model's alone to check; no test here plays them.

The runs are random, not every run: from each starting state TLC walks 20 steps, choosing among the steps the model allows. The numbers under "Results" say how many, and how often each answer came up. A run that no walk took was not played.

Starting states (`Replay.tla`): `R3` host root, a root process with a user's groups, a free slot; `U3` the same with a host user in the place of host root; `C3` host root, a process in a cell, a free slot; `D3` a host user, a process in a cell, a free slot; `C4` host root, one process in each of two cells, a free slot; `R4` host root, two root processes with a user's groups, a free slot. Random walks from those seldom enter a cell (the first control showed it, below), so three more start one exec away from it: `J3` host root, a process that has asked for a cell, given up root and leads a session of its own, a free slot; `H3` the same in the host's session; `K4` as `J3` with a child the process forked before it asked. The test builds a starting state by the steps the model's comments name (a process in a cell: asks for a cell, gives up its IDs, enters by exec), then checks it like any other state.

## What is compared

For every live process, after every step: its cell (`kern.pukara.cell`); its three user IDs, three group IDs and groups; its session; its one descriptor (which kind, at which number; a socket's SIGIO owner); and for every process slot, live or not: the answer to `kill(pid, 0)`, to `fcntl(F_SETOWN)`, whether `kern.proc` lists it, and the parent ID it is shown.

What the model refuses is asked for, and must be refused with the model's error: fork and a new thread (`EAGAIN`), exec (`EPERM`), a new cell (`EPERM`, `EBUSY`, `ECANCELED`), the kill of a cell (`EPERM`, `ESRCH`), `setsid`, `setgroups`, `setresuid` and `setresgid` to an ID the process may not take, `ptrace(PT_ATTACH)` and `ktrace` of every process the model says cannot be attached to or traced, each with the model's error (`ESRCH` first, outside the cell).

What the model lets happen is made to happen only when the run takes that step; the test does not attach or trace just to see that it may.

## What is not compared

- **Runs with something between a check and its commit**, as said.
- **A socket after a fork.** The model gives parent and child each their own descriptor; the kernel has them share one file, so `F_SETOWN` by one shows in the other. The test does not compare the SIGIO owner of a socket that a fork has shared (it counts how often: "ALLOWED" in its output). `../results.md` lists this under the model's abstractions. What it can hide is not known from this test.
- **An owner that has ended.** The model keeps its name on the socket; the kernel forgets it. Counted, not compared.
- **The terminal** (`TakeCtty`, `TtySetPgrp`, a descriptor of kind `tty`), **ktrace that succeeds** (`KtraceStart`, `KtrOpen`: only its refusals are asked for), **what a kqueue watches** (`KqWatch`), **the cap being lowered** (`LowerCap`: the kernel's cap only goes down, so one boot could play one run), **more than one thread** (`MaxThreads = 1`; a thread's refusal is asked for, its creation is not played), **set-ID programs** (`ExecFiles = {"plain"}`), **memory and register requests of ptrace**. The agent has the requests for most of these; the test does not use them yet.
- **Numbers.** The model's cells 1, 2, 3 are whatever the kernel's counter gives; its process slots are whatever process IDs the kernel gives.

## Results

Kernel: the image of commit `37c5777` (`build/stage1`, PukaraBSD 8.0 GENERIC.MP, QEMU TCG, 2 processors, single-user).

### First round, 2026-12-13: the model as committed

2,400 runs, 400 from each of the six starting states there were then. Of the first 1,200 (`C3`, `C4`, `D3`), 566 went as the model says and 634 did not. (The other 1,200 stopped in their first state on a fault of the test: it took a cell number the kernel had already given out for one that does not exist yet. Fixed: the test now asks the kernel where its counter stands.)

Every difference was read against the kernel's source (`build/stage1/ksrc/sys/kern`). Five were the model's, one the test's:

| What differed | The kernel | The model said | Whose | What was done |
|---|---|---|---|---|
| A kqueue after fork | The child has none: `fdcopy()` (`kern_descrip.c`) leaves a kqueue out. | The child holds it. | Model: it allowed more than the kernel. | `ForkCommit` does not copy a kqueue. |
| A tracer exits | `exit1()` (`kern_exit.c`) sends SIGKILL to every process it was tracing. | The traced process lives on, back under its parent. | Model: more than the kernel. | `Exit` marks them killed. |
| Attach to one's own tracer | `EINVAL`: rule (7) of `ptrace_ctrl()`, an ancestor of the caller, which a tracer is. | Allowed. | Model: more than the kernel. | `AttachAns` has the kernel's tests in the kernel's order. |
| Attach to a grandchild | Allowed: rule (5.5) is "a descendant" (`inferior()`), and a traced process hangs under its tracer. | `EPERM`: only a child. | **Model: less than the kernel.** A run the kernel can make was missing from every check. | The same: `Inferior(q, p)`. |
| Attach by a user to a process that has set an ID since its exec | `EPERM`: rule (5), `PS_SUGID` or `PS_SUGIDEXEC`. | Allowed. | Model: more than the kernel. | Two fields, `sugid` and `sugidx`, set and cleared where the kernel does; used by attach, by `kill` (`cansignal()`: only the real ID of such a process counts) and by ktrace (`ktrcanset()`). |
| `getsid` of a process whose session leader has ended | No answer (`ESRCH`). | The test took the missing answer for the host's session. | Test. | The test compares "a session whose leader has ended". |

One of them matters more than the rest: where the model allowed less than the kernel, the 62 checks had searched fewer runs than the kernel can make. The other four model faults had it search more.

### Second round: the test caught the correction

The first correction had `setresuid` and `setresgid` set `PS_SUGID` when they change nothing. They do not (`kern_prot.c`: "no change", an early return); `setgroups` does, whatever the groups were. 245 of 400 runs of `C3` differed on it. Corrected.

### Third round: the corrected model

400 runs of 20 steps from each of the nine starting states, 3,600 runs. Every run went as the model says.

| Start | Seed | Runs | As the model says | Steps played | Answers compared | Not compared: shared socket | Not compared: ended owner |
|---|---|---|---|---|---|---|---|
| `R3` | 6250 | 400 | 400 | 6,347 | 240,405 | 784 | 16 |
| `U3` | 8441 | 400 | 400 | 6,900 | 288,227 | 1,223 | 26 |
| `C3` | 2210 | 400 | 400 | 5,720 | 201,804 | 862 | 2 |
| `D3` | 1349 | 400 | 400 | 5,536 | 204,244 | 982 | 6 |
| `C4` | 1975 | 400 | 400 | 7,011 | 409,617 | 804 | 12 |
| `R4` | 3892 | 400 | 400 | 7,565 | 459,699 | 816 | 61 |
| `J3` | 3991 | 400 | 400 | 5,417 | 196,803 | 789 | 3 |
| `H3` | 1712 | 400 | 400 | 5,659 | 200,580 | 812 | 22 |
| `K4` | 3097 | 400 | 400 | 6,925 | 445,884 | 1,130 | 21 |
| | | 3,600 | 3,600 | 57,080 | 2,647,263 | 8,202 | 169 |

(`R4` was played with the test one line older than the committed one: a warning silenced, nothing else.)

What these numbers are not: they are not every run. 3,600 random walks out of a number nobody counted; a rule that only a rare run touches may not have been touched. The control below says what kind of rule the walks do reach.

Two faults of the test were found on the way and fixed, neither a difference between model and kernel. (1) A traced process stops whenever a signal comes for it, and its tracer must let it go on; with a chain (p1 traces p3, p3 traces p4) the tracer in the middle was itself stopped, and the test waited for it for ever. One session stood still for an hour on this before it was seen. The test now lets stopped processes go on from the top of a chain down, and every wait in it has a limit: after two minutes with nothing done it prints what it was doing and every process, and ends with status 3. (2) The same chain made 2 of 400 `K4` runs and 1 control run differ ("no stop in 10 s"); they agree since.

The 62 checks of `../results.md` were run again on the corrected model: the same 62 verdicts.

### The control: does the test see a kernel that differs?

The kernel cannot be changed for a test of this kind without a build per change, so the control changes the other side: runs of the model with one of its rules removed (`Mutation`, as in `../results.md`), played against the kernel that has the rule. Each file must show differences.

200 runs each.

| Rule removed from the model | Start | Runs that differ | What the kernel answered instead |
|---|---|---|---|
| `cell_ppid()`: the parent shown to a process in a cell (`PpidPlain`) | `C3` | 53 of 200 | The parent ID 0 where the changed model shows the real one. |
| No new session at entry (`NoSession`) | `C3` | 1 of 200 | |
| The same | `H3` | 54 of 200 | The process leads a session of its own; `F_SETOWN` to it from the host's session is refused. |
| Entry refused while a child lives (`NoAlone`) | `C3` | 0 of 200 | |
| The same | `R3` | 1 of 200 | |
| The same | `K4` | 57 of 200 | The exec is refused (`EPERM`). |
| The kill of a cell marks the process that has asked for it (`KillNoPending`) | `C3` | 0 of 200 | |
| The same | `J3` | 25 of 200 | The process is gone after its exec (`ESRCH`, end of file). |
| The cell asked for is not inherited at fork (`InheritNext`) | `J3` | 69 of 200 | The fork is refused (`EAGAIN`). |
| A fork in flight counts toward the cap (`NoPending`) | `C3` | 0 of 200 | |

Read with care:

- From `C3` and `R3` three controls showed nothing or one run: random walks from there seldom bring a process to the door of a cell. That is why `J3`, `H3` and `K4` exist; from them the same three rules show in 25 to 57 of 200 runs. The 2,400 runs from the first six starting states therefore say little about the rules of entry; the 1,200 from the last three are the ones that test them.
- `NoPending` shows nothing, and cannot: the rule is about a fork that is in flight while another starts, and this test never has a system call in flight when the next one begins ("Which runs"). It is the limit of the test, measured.
- A control changes the model, not the kernel. It shows that the test sees a difference of that kind; it does not show that the test would see every fault a kernel could have.

### Afterwards: the model was corrected again; the played runs still are its runs

The same day the model was read against the kernel's source for what this test cannot play (`../results.md`, "The model read against the source"), and corrected in four places: set-ID programs run by a traced process, the end of a trace at a set-ID exec, a trace root set, and a session that controls a terminal. None of the four is in a played run (no set-ID program, no trace that succeeds, no terminal). To see that, the nine sets of 400 runs were made again from the corrected model with the same seeds and compared with the files that were played: the same 57,080 steps and the same answers. Three files are the same byte for byte; the other six were made before the answers got an eighteenth field per process and differ only in that field being there.

The reading found a rule the kernel has and no test had played: a process whose session controls a terminal does not enter a cell, whichever descriptor the terminal is. It is now a check of the cell test in the boot test (`cells-test.sh`, 4a), with its control.

## How to run it

```
# runs: 400 random runs of 20 steps from one starting state
sh run-tlc.sh JAR_DIR OUT_DIR C3-deep 400 20 SEED
python3 mkruns.py OUT_DIR/C3-deep-runs C3.jsonl
# the agent, with the release's compiler (a builder job; -static -pie -lpthread)
# then, in the image booted single-user, as root:
perl cell-replay.pl /path/to/cell-replay-agent C3.jsonl
```

The test prints one `DIFFERENCE` line per kind of difference with the first run that showed it (the run's steps, so it can be played by hand), `ALLOWED` lines for what it does not compare, and a `RESULT` line. It exits 0 only if every run went as the model says.

## In the boot test (decision GV, 2026-12-14)

The maintainer decided that a fixed file of runs is played in the boot test. `gate/` holds it:

| File | What it is |
|---|---|
| `gate/runs.jsonl` | 300 random runs of 20 steps: 100 each from `J3-deep`, `H3-deep` and `K4-deep`, the three starting states beside a cell (seeds 20261214, 20261215, 20261216). |
| `gate/control.jsonl` | 40 runs of `J3-InheritNext`, the model without one of its rules (seed 20261217). |
| `gate/make.sh` | Makes both: `sh gate/make.sh JAR_DIR WORK_DIR`. TLC makes random runs with one worker, so the same model and TLC v1.8.0 give the same bytes; made twice, they were. |
| `gate/made-from.sha256` | The files the runs depend on: the model, `MC.tla`, `Replay.tla`, the four configurations, `mkruns.py`, `run-tlc.sh`, `make.sh`. |

`scripts/alpha/jobs/userland.sh` builds the agent with the release's compiler; `make-release.py` puts it, the test and the two files under `/usr/pukara/share/tests/cell-replay`, and refuses to build a release when a file named in `made-from.sha256` is another file now, so runs of an older text of the model are not played against the kernel as if they were the model's. After any change to one of those files, a comment included: run `make.sh` and commit the three files it writes.

The step `cell-model-replay` of `scripts/alpha/boot-test.py` boots the image on a new layer (the test lowers the kernel's cap on a cell's processes, which stays until the next boot) and, logged in as root with the system up, plays the control and then the runs. It passes only if at least one control run differs from the kernel and every one of the 300 runs ends as the model says.

First run, commit `1e7e43c` (`boot-test-20261214T023400Z.txt`), securelevel 2, load-time verification enforcing: 14 of the 40 control runs differ (the fork the changed rule lets through is refused with `EAGAIN`, as in the table of controls above); 300 of 300 runs as the model says, 4,394 steps played, 205,178 answers compared, 366 s. The same two files played in single-user mode on the image of `37c5777` gave the same counts. Until this run the replay had only run in single-user mode.

Two kernels changed on purpose were put under the step (2026-12-14; `docs/research/trials/r1-gate/mutations/kernel-gv.py`), and each fails it: with a cell that sees every process, 48 of the 300 runs differ, at a `kill` from a cell to a process outside it; with a fork allowed to a process that waits to enter a cell, all 300 differ in their first state. The control passed under both, under the second for other differences than the one it was made for: it shows only that the comparison can see a difference.

What the step does not do: it plays only those runs; new random runs are still made and played by hand, as above. What the replay plays no run of (something between a check and its commit, a terminal, a trace that succeeds, a second thread, a set-ID program) is not played here either.
