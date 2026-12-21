------------------------------ MODULE CellModel ------------------------------
(***************************************************************************)
(* The cell rules of the PukaraBSD prototype as committed: patch           *)
(* patches/prototype/0101-cells-and-load-time-verification.patch over      *)
(* OpenBSD 8.0, read against docs/specs/cell-interface.md. Third audit,    *)
(* R12 (decision BT); trial pol2-r12-tla. It models the code, not what     *)
(* the spec wishes: each action names the kernel function it stands for,   *)
(* and "patch N" is a line of the patch file.                              *)
(*                                                                         *)
(* Abstractions (each argued in results.md):                               *)
(*  - A process slot is used once: PIDs are not reused, and a dead slot    *)
(*    answers like an unused PID (zombies are not modelled).               *)
(*  - Credentials belong to the process. OpenBSD also keeps a copy per     *)
(*    thread, refreshed at system call entry; no thread can introduce an   *)
(*    ID 0 that the copy lacks without having one already.                 *)
(*  - A system call is one step, except fork and exec, which are split     *)
(*    where the kernel checks and commits at different times. A fork or    *)
(*    exec that fails after its check returns to a state that is reachable *)
(*    without the check, so failures after the check are left out.         *)
(*  - Signals are modelled by their answer, except the SIGKILLs that the   *)
(*    cell code itself sends (cell_kill, cell_fork_child,                  *)
(*    cell_exec_commit), which are the field "killed" (pending SIGKILL).   *)
(*  - Not modelled: sessions, process groups, terminals, kqueue, file      *)
(*    descriptors, System V IPC, the parts of the boundary the prototype   *)
(*    does not separate at all (spec, "What the prototype does not         *)
(*    separate yet").                                                      *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets, TLC

CONSTANTS
    Procs,          \* process slots (strings)
    Cells,          \* cell numbers other than 0
    UIDs, GIDs,     \* abstract user and group IDs: 0 root, 2 kmem, 1000 a user
    PrivGroups,     \* groups that give power over the system: {0, 2}
    GroupSets,      \* the supplementary group sets setgroups(2) may install
    ExecFiles,      \* programs exec may run: "plain", "suid0", "sgid0", "sgid2"
    MaxThreads,     \* most threads in one process (OpenBSD's maxthread)
    MaxDying,       \* PUKARA_CELL_MAXDYING (64 in sys/pukara.h)
    InitCap,        \* cell_maxproc at boot (256, patch 406)
    InitProcs,      \* the processes at the start, a function on Procs
    InitDying,      \* the dying table at the start (normally {})
    Immortal,       \* slots that never exit (host root's kctl, for P7L)
    Actions,        \* the actions this configuration runs
    KillTarget,     \* the cell P7L is about
    NoProc,         \* "no tracer"
    InitProc,       \* PID 1, init: cell 0, never exits
    SingleThread,   \* sys_execve: single_thread_set() before the check (M1: FALSE)
    ForkChildKill,  \* fork1: cell_fork_child() (M2: FALSE)
    ExecDyingKill   \* cell_exec_commit(): SIGKILL into a dying cell (M3: FALSE)

VARIABLES
    pr,     \* pr[p]: one process slot (record below)
    dying,  \* cell_dying[] (patch 407), a set: entries are never removed
    cap     \* cell_maxproc (patch 406)

vars == <<pr, dying, cap>>

Rec == [st      : {"unborn", "alive", "dead"},
        cell    : {0} \cup Cells,          \* ps_cell
        next    : {0} \cup Cells,          \* ps_cellnext
        uid     : UIDs \X UIDs \X UIDs,    \* real, effective, saved
        gid     : GIDs \X GIDs \X GIDs,    \* real, effective, saved
        groups  : SUBSET GIDs,             \* supplementary groups
        nthr    : 0..MaxThreads,           \* threads
        forking : 0..MaxThreads,           \* threads between ForkCheck and ForkCommit
        execing : BOOLEAN,                 \* a thread between ExecCheck and ExecCommit
        efile   : ExecFiles,               \* ... running this program
        estrip  : BOOLEAN,                 \* ... with its set-ID bits ignored
        parent  : Procs \cup {InitProc},
        tracer  : Procs \cup {NoProc},
        killed  : BOOLEAN]                 \* SIGKILL pending

TypeOK == /\ pr \in [Procs -> Rec]
          /\ dying \subseteq Cells
          /\ cap \in 1..InitCap

-----------------------------------------------------------------------------
(* Helpers, each a function of the patch or of OpenBSD *)

RECURSIVE SumOver(_, _)
SumOver(f, S) == IF S = {} THEN 0
                 ELSE LET x == CHOOSE y \in S : TRUE IN f[x] + SumOver(f, S \ {x})

Alive(p) == pr[p].st = "alive"
Unborn == {p \in Procs : pr[p].st = "unborn"}
Euid(p) == pr[p].uid[2]
UIDsOf(p) == {pr[p].uid[1], pr[p].uid[2], pr[p].uid[3]}
GIDsOf(p) == {pr[p].gid[1], pr[p].gid[2], pr[p].gid[3]}

\* The processes of cell c on allprocess, as cell_fork_allowed() counts them
\* (patch 438-455). A child is on allprocess from process_new() on
\* (OpenBSD kern_fork.c:300); an exiting process leaves it in exit1().
Count(c) == Cardinality({p \in Procs : Alive(p) /\ pr[p].cell = c})
Threads(c) == SumOver([p \in Procs |-> IF Alive(p) /\ pr[p].cell = c THEN pr[p].nthr ELSE 0], Procs)
InFlightForks == SumOver([p \in Procs |-> pr[p].forking], Procs)

\* suser() as the patch changes it (patch 335-348): never in a cell.
SUser(p) == pr[p].cell = 0 /\ Euid(p) = 0
\* pukara_privileged() (patch 878-887): suser() and cell 0.
Privileged(p) == SUser(p) /\ pr[p].cell = 0
\* cell_visible() (patch 415-418).
Visible(p, q) == pr[p].cell = 0 \/ pr[p].cell = pr[q].cell
\* cell_after_exec() (patch 481-484).
AfterExec(p) == IF pr[p].cell # 0 THEN pr[p].cell ELSE pr[p].next
\* cell_exec_allowed() (patch 493-508): EPERM.
ExecRefused(p) == AfterExec(p) # 0 /\
                  (0 \in UIDsOf(p) \/ 0 \in GIDsOf(p) \/ 0 \in pr[p].groups)
\* cell_fork_allowed() (patch 438-455): EAGAIN.
ForkRefused(p) == pr[p].cell # 0 /\ (pr[p].cell \in dying \/ Count(pr[p].cell) >= cap)
Idle(p) == pr[p].nthr - pr[p].forking - (IF pr[p].execing THEN 1 ELSE 0)

\* A thread of p can begin a system call: p is alive, has an idle thread,
\* has no SIGKILL pending (it would take it first, on its way back to user
\* mode), and no other thread holds p single-threaded for an exec.
CanStart(p) == /\ Alive(p)
               /\ ~pr[p].killed
               /\ Idle(p) >= 1
               /\ SingleThread => ~pr[p].execing

-----------------------------------------------------------------------------
(* Answers to queries from p about q; a query changes no state *)

\* cansignal() in kern_sig.c: root, itself, or matching user IDs.
CanSignal(p, q) == \/ p = q
                   \/ Euid(p) = 0
                   \/ {pr[p].uid[1], pr[p].uid[2]} \cap {pr[q].uid[1], pr[q].uid[3]} # {}
\* kill(2) of one PID: sys_kill(), with the patch's test (patch 1148-1160).
SignalAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                   ELSE IF ~Visible(p, q) THEN "ESRCH"
                   ELSE IF ~CanSignal(p, q) THEN "EPERM" ELSE "OK"
\* ptrace(PT_ATTACH): ptrace_ctrl() (sys_process.c:346-) with the patch's
\* test (patch 1312-1326) after OpenBSD's (1) itself and (2) system process
\* (no system processes here); (3) already traced; (4) not owned, and
\* kern.global_ptrace = 0 (only descendants), unless root.
AttachAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                   ELSE IF q = p THEN "EINVAL"
                   ELSE IF ~Visible(p, q) THEN "ESRCH"
                   ELSE IF pr[q].tracer # NoProc THEN "EBUSY"
                   ELSE IF ~(SUser(p) \/ (pr[p].uid[1] = pr[q].uid[1] /\ pr[q].parent = p))
                        THEN "EPERM"
                   ELSE "OK"
\* process_checktracestate() (sys_process.c): not traced EPERM, traced by
\* another EBUSY.
TraceState(p, q) == IF pr[q].tracer = NoProc THEN "EPERM"
                    ELSE IF pr[q].tracer # p THEN "EBUSY" ELSE "OK"
\* PT_CONTINUE (which also sets the PC and delivers a chosen signal),
\* PT_STEP, PT_KILL, PT_DETACH and the state requests: process_tprfind(),
\* then process_checktracestate() only; no cell test (spec rule 9).
ControlAns(p, q) == IF ~Alive(q) THEN "ESRCH" ELSE TraceState(p, q)
\* Memory and registers: ptrace_ustate() calls process_tprfind(),
\* process_checktracestate(), and only then process_checkioperm(), where
\* the patch tests the cell (patch 1327-1337).
MemAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                ELSE IF TraceState(p, q) # "OK" THEN TraceState(p, q)
                ELSE IF ~Visible(p, q) THEN "ESRCH" ELSE "OK"
\* ktrace(2) of one PID: ktrops() -> ktrcanset(), false outside the cell
\* (patch 292-302), so the answer is EPERM.
KtrCanset(p, q) == /\ Visible(p, q)
                   /\ \/ Euid(p) = 0
                      \/ /\ Euid(p) = pr[q].uid[1] /\ pr[q].uid[1] = pr[q].uid[3]
                         /\ pr[p].gid[1] = pr[q].gid[1] /\ pr[q].gid[1] = pr[q].gid[3]
KtraceAns(p, q) == IF ~Alive(q) THEN "ESRCH" ELSE IF ~KtrCanset(p, q) THEN "EPERM" ELSE "OK"
\* fcntl(F_SETOWN) to one PID: sigio_setown(), EPERM outside the cell
\* (patch 1161-1173); OpenBSD's own session test follows ("OK" = passes).
SetownAns(p, q) == IF ~Alive(q) THEN "ESRCH" ELSE IF ~Visible(p, q) THEN "EPERM" ELSE "OK"
\* kern.proc: sysctl_doproc() lists q to p only if cell_visible().
Listed(p, q) == Alive(q) /\ Visible(p, q)

-----------------------------------------------------------------------------
(* Actions *)

\* fork1(): cell_fork_allowed() (patch 253-264), before fork1 can sleep in
\* uvm_uarea_alloc(), thread_new() and process_new() (kern_fork.c:395-407).
\* A free slot is kept for every fork in flight.
ForkCheck(p) ==
    /\ "Fork" \in Actions
    /\ CanStart(p)
    /\ ~ForkRefused(p)
    /\ Cardinality(Unborn) > InFlightForks
    /\ pr' = [pr EXCEPT ![p].forking = @ + 1]
    /\ UNCHANGED <<dying, cap>>

\* process_new() copies ps_startcopy..ps_endcopy, which holds ps_cell and
\* ps_cellnext (patch 1342-1352), and puts the child on allprocess; then,
\* with no sleep between, cell_fork_child() (patch 265-279, 466-473) sends
\* SIGKILL if the cell is dying now.
ForkCommit(p) ==
    /\ "Fork" \in Actions
    /\ Alive(p)
    /\ pr[p].forking >= 1
    /\ Unborn # {}
    /\ LET c == CHOOSE x \in Unborn : TRUE
           kill == ForkChildKill /\ pr[p].cell # 0 /\ pr[p].cell \in dying
       IN pr' = [pr EXCEPT ![p].forking = @ - 1,
                           ![c] = [st |-> "alive", cell |-> pr[p].cell, next |-> pr[p].next,
                                   uid |-> pr[p].uid, gid |-> pr[p].gid,
                                   groups |-> pr[p].groups, nthr |-> 1, forking |-> 0,
                                   execing |-> FALSE, efile |-> "plain", estrip |-> FALSE,
                                   parent |-> p, tracer |-> NoProc, killed |-> kill]]
    /\ UNCHANGED <<dying, cap>>

\* __tfork(2) -> thread_fork() (kern_fork.c:549-): no cell test.
ThreadNew(p) ==
    /\ "ThreadNew" \in Actions
    /\ CanStart(p)
    /\ pr[p].nthr < MaxThreads
    /\ pr' = [pr EXCEPT ![p].nthr = @ + 1]
    /\ UNCHANGED <<dying, cap>>

\* sys_execve(): single_thread_set(SINGLE_UNWIND | SINGLE_DEEP)
\* (kern_exec.c:345) waits until every other thread is parked, threads
\* asleep in fork1() included; then cell_exec_allowed() (patch 216-230),
\* then check_exec() ignores set-ID bits when cell_after_exec() is not 0
\* (patch 190-200).
ExecCheck(p, f) ==
    /\ "Exec" \in Actions
    /\ CanStart(p)
    /\ ~pr[p].execing
    /\ SingleThread => pr[p].forking = 0
    /\ ~ExecRefused(p)
    /\ pr' = [pr EXCEPT ![p].execing = TRUE, ![p].efile = f, ![p].estrip = (AfterExec(p) # 0)]
    /\ UNCHANGED <<dying, cap>>

\* Past the point of no return: single_thread_set(SINGLE_EXIT)
\* (kern_exec.c:511), cell_exec_commit() (patch 231-240, 520-529), the
\* set-ID change (kern_exec.c:674-690) and the saved IDs set to the
\* effective ones (kern_exec.c:757-762).
ExecCommit(p) ==
    /\ "Exec" \in Actions
    /\ Alive(p)
    /\ pr[p].execing
    /\ pr[p].forking = 0
    /\ LET enter == pr[p].cell = 0 /\ pr[p].next # 0
           newcell == IF enter THEN pr[p].next ELSE pr[p].cell
           e == IF pr[p].efile = "suid0" /\ ~pr[p].estrip THEN 0 ELSE pr[p].uid[2]
           g == IF pr[p].efile = "sgid0" /\ ~pr[p].estrip THEN 0
                ELSE IF pr[p].efile = "sgid2" /\ ~pr[p].estrip THEN 2
                ELSE pr[p].gid[2]
       IN pr' = [pr EXCEPT ![p].cell = newcell,
                           ![p].next = 0,
                           ![p].killed = @ \/ (enter /\ ExecDyingKill /\ newcell \in dying),
                           ![p].uid = <<@[1], e, e>>,
                           ![p].gid = <<@[1], g, g>>,
                           ![p].nthr = 1,
                           ![p].execing = FALSE, ![p].efile = "plain", ![p].estrip = FALSE]
    /\ UNCHANGED <<dying, cap>>

\* kern.pukara.cell write: pukara_sysctl() KERN_PUKARA_CELL: privileged,
\* then EBUSY for a dying cell (patch 910-929). A process sets its own next.
SetNext(p, v) ==
    /\ "SetNext" \in Actions
    /\ CanStart(p)
    /\ Privileged(p)
    /\ ~(v # 0 /\ v \in dying)
    /\ pr[p].next # v
    /\ pr' = [pr EXCEPT ![p].next = v]
    /\ UNCHANGED <<dying, cap>>

\* setresuid(2): unprivileged, each new ID is one of the three present ones.
SetUid(p, r, e, s) ==
    /\ "SetCred" \in Actions
    /\ CanStart(p)
    /\ SUser(p) \/ {r, e, s} \subseteq UIDsOf(p)
    /\ <<r, e, s>> # pr[p].uid
    /\ pr' = [pr EXCEPT ![p].uid = <<r, e, s>>]
    /\ UNCHANGED <<dying, cap>>

\* setresgid(2): the same rule for group IDs.
SetGid(p, r, e, s) ==
    /\ "SetCred" \in Actions
    /\ CanStart(p)
    /\ SUser(p) \/ {r, e, s} \subseteq GIDsOf(p)
    /\ <<r, e, s>> # pr[p].gid
    /\ pr' = [pr EXCEPT ![p].gid = <<r, e, s>>]
    /\ UNCHANGED <<dying, cap>>

\* setgroups(2): suser() only.
SetGroups(p, G) ==
    /\ "SetCred" \in Actions
    /\ CanStart(p)
    /\ SUser(p)
    /\ G # pr[p].groups
    /\ pr' = [pr EXCEPT ![p].groups = G]
    /\ UNCHANGED <<dying, cap>>

\* kern.pukara.cellkill: pukara_sysctl() KERN_PUKARA_CELLKILL -> cell_kill()
\* (patch 532-553): ENOSPC (no step) once the table is full, else the cell
\* is added and every process in it gets SIGKILL.
Kill(p, c) ==
    /\ "Kill" \in Actions
    /\ CanStart(p)
    /\ Privileged(p)
    /\ c \in dying \/ Cardinality(dying) < MaxDying
    /\ dying' = dying \cup {c}
    /\ pr' = [q \in Procs |-> IF Alive(q) /\ pr[q].cell = c
                              THEN [pr[q] EXCEPT !.killed = TRUE] ELSE pr[q]]
    /\ UNCHANGED cap

\* kern.pukara.cellmaxproc write: only ever lowered (patch 964-981).
LowerCap(p, v) ==
    /\ "LowerCap" \in Actions
    /\ CanStart(p)
    /\ Privileged(p)
    /\ v < cap
    /\ cap' = v
    /\ UNCHANGED <<pr, dying>>

\* exit1(): voluntary, or the pending SIGKILL taken. SINGLE_EXIT waits for
\* threads asleep in fork1() or in an exec. Children go to init; tracees
\* are let go.
Exit(p) ==
    /\ "Exit" \in Actions
    /\ Alive(p)
    /\ p \notin Immortal
    /\ pr[p].forking = 0 /\ ~pr[p].execing
    /\ pr' = [q \in Procs |->
                IF q = p THEN [pr[q] EXCEPT !.st = "dead", !.nthr = 0, !.tracer = NoProc]
                ELSE [pr[q] EXCEPT !.parent = IF @ = p THEN InitProc ELSE @,
                                   !.tracer = IF @ = p THEN NoProc ELSE @]]
    /\ UNCHANGED <<dying, cap>>

\* ptrace(PT_ATTACH) that succeeds.
TraceAttach(p, q) ==
    /\ "Trace" \in Actions
    /\ CanStart(p)
    /\ AttachAns(p, q) = "OK"
    /\ pr' = [pr EXCEPT ![q].tracer = p]
    /\ UNCHANGED <<dying, cap>>

Init == /\ pr = InitProcs
        /\ dying = InitDying
        /\ cap = InitCap

Next == \/ \E p \in Procs : \/ ForkCheck(p) \/ ForkCommit(p) \/ ThreadNew(p)
                            \/ ExecCommit(p) \/ Exit(p)
        \/ \E p \in Procs, f \in ExecFiles : ExecCheck(p, f)
        \/ \E p \in Procs, v \in {0} \cup Cells : SetNext(p, v)
        \/ \E p \in Procs, r \in UIDs, e \in UIDs, s \in UIDs : SetUid(p, r, e, s)
        \/ \E p \in Procs, r \in GIDs, e \in GIDs, s \in GIDs : SetGid(p, r, e, s)
        \/ \E p \in Procs, G \in GroupSets : SetGroups(p, G)
        \/ \E p \in Procs, c \in Cells : Kill(p, c)
        \/ \E p \in Procs, v \in 1..InitCap : LowerCap(p, v)
        \/ \E p \in Procs, q \in Procs : TraceAttach(p, q)

Spec == Init /\ [][Next]_vars

\* For P7L: host root keeps killing KillTarget, and each process's forks
\* and execs in flight finish and its pending SIGKILL is taken. Fairness is
\* per process, as the scheduler gives each thread its turn: stated on "some
\* process" (the first run, tlc/P7L-room-firstrun.out), host root's own
\* endless execs satisfied it while a killed process's exec never finished.
\* Kill is strongly fair ("repeated" in the spec: host root keeps trying);
\* weakly fair (the second run, tlc/P7L-room-secondrun.out), it was enabled
\* only between host root's own execs, so it could be put off for ever.
LiveSpec == /\ Spec
            /\ SF_vars(\E p \in Procs : Kill(p, KillTarget))
            /\ \A p \in Procs : /\ WF_vars(ForkCommit(p))
                                /\ WF_vars(ExecCommit(p))
                                /\ WF_vars(pr[p].killed /\ Exit(p))

-----------------------------------------------------------------------------
(* Properties: the spec's "Invariants for the model", then the extensions *)

\* P1 Containment (action).
Containment == [][\A p \in Procs : pr[p].cell # 0 => pr'[p].cell = pr[p].cell]_vars

\* P2 Inheritance (action): a child gets its parent's cell and next.
Inheritance == [][\A c \in Procs :
                    (pr[c].st = "unborn" /\ pr'[c].st = "alive") =>
                        /\ pr'[c].cell = pr[pr'[c].parent].cell
                        /\ pr'[c].next = pr[pr'[c].parent].next]_vars

\* P3 No root (state).
NoRoot == \A p \in Procs : Alive(p) /\ pr[p].cell # 0 =>
              0 \notin UIDsOf(p) /\ 0 \notin GIDsOf(p) /\ 0 \notin pr[p].groups

\* P4 Authority (action), stated on the state it changes rather than on the
\* action's name: a next cell is named, a cell is added to dying, or the cap
\* changes only when a privileged process is there to do it.
SomePrivileged == \E p \in Procs : Alive(p) /\ Privileged(p)
Authority == [][ /\ \A p \in Procs : (Alive(p) /\ pr'[p].next # pr[p].next /\ pr'[p].next # 0)
                                     => Privileged(p)
                 /\ dying' # dying => SomePrivileged
                 /\ cap' # cap => SomePrivileged ]_vars

\* P5 Visibility (state), one invariant per interface.
VisSignal  == \A p, q \in Procs : Alive(p) /\ p # q /\ SignalAns(p, q) = "OK" => Visible(p, q)
VisAttach  == \A p, q \in Procs : Alive(p) /\ AttachAns(p, q) = "OK" => Visible(p, q)
VisControl == \A p, q \in Procs : Alive(p) /\ ControlAns(p, q) = "OK" => Visible(p, q)
VisMem     == \A p, q \in Procs : Alive(p) /\ MemAns(p, q) = "OK" => Visible(p, q)
VisKtrace  == \A p, q \in Procs : Alive(p) /\ p # q /\ KtraceAns(p, q) = "OK" => Visible(p, q)
VisList    == \A p, q \in Procs : Alive(p) /\ Listed(p, q) => Visible(p, q)

\* P6 Dying is final: the table only grows (action), and every live process
\* of a dying cell has SIGKILL pending, so none runs there (state).
DyingGrows == [][dying \subseteq dying']_vars
DyingKilled == \A p \in Procs : Alive(p) /\ pr[p].cell \in dying => pr[p].killed

\* P7 Kill ends, safety form: a cell with processes can still be killed.
KillRoom == \A c \in Cells : (\E p \in Procs : Alive(p) /\ pr[p].cell = c)
                                 => (c \in dying \/ Cardinality(dying) < MaxDying)

\* P7L Kill ends, liveness (with LiveSpec).
Empty(c) == \A p \in Procs : Alive(p) => pr[p].cell # c
KillEnds == <>[]Empty(KillTarget)

\* P8 Cap: it never rises (action); no cell above it (state); P8b: no step
\* that adds to a cell leaves it above the cap (action).
CapNeverRises == [][cap' <= cap]_vars
CapHolds == \A c \in Cells : Count(c) <= cap
CapAdd == [][\A c \in Cells : (Count(c))' > Count(c) => (Count(c))' <= cap']_vars

\* X1 No privileged group in a cell (state).
NoPrivGroup == \A p \in Procs : Alive(p) /\ pr[p].cell # 0 =>
                   (GIDsOf(p) \cup pr[p].groups) \cap PrivGroups = {}

\* X2 Threads of a cell within the cap (state).
ThreadCap == \A c \in Cells : Threads(c) <= cap

\* X3 For a caller in a cell, a process outside it answers as an unused PID.
Outside(p, q) == Alive(p) /\ pr[p].cell # 0 /\ Alive(q) /\ pr[q].cell # pr[p].cell
X3Kill    == \A p, q \in Procs : Outside(p, q) => SignalAns(p, q) = "ESRCH"
X3Attach  == \A p, q \in Procs : Outside(p, q) => AttachAns(p, q) = "ESRCH"
X3List    == \A p, q \in Procs : Outside(p, q) => ~Listed(p, q)
X3Ktrace  == \A p, q \in Procs : Outside(p, q) => KtraceAns(p, q) = "ESRCH"
X3Setown  == \A p, q \in Procs : Outside(p, q) => SetownAns(p, q) = "ESRCH"
X3Control == \A p, q \in Procs : Outside(p, q) => ControlAns(p, q) = "ESRCH"
X3Mem     == \A p, q \in Procs : Outside(p, q) => MemAns(p, q) = "ESRCH"

\* X4 No answer to a caller in a cell names a process outside it: getppid(2)
\* and each kern.proc entry's parent ID. PID 1 is allowed (it tells nothing).
X4Ppid == \A p \in Procs : Alive(p) /\ pr[p].cell # 0 =>
              \/ pr[p].parent = InitProc
              \/ pr[pr[p].parent].cell = pr[p].cell
=============================================================================
