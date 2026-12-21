------------------------------ MODULE CellModel ------------------------------
(***************************************************************************)
(* The cell rules of the PukaraBSD kernel as they stand on branch          *)
(* stage1-gn of build/stage1/ksrc (decisions CR, FS, GB, GC, GE, GL, GN; *)
(* first written for stage1-gb, then stage1-gc, commit e38c8ae),          *)
(* read against docs/specs/cell-interface.md (rules 1 to 18). It models    *)
(* the code, not what the spec wishes: each action names the kernel        *)
(* function it stands for (sys/kern/kern_pukara.c unless another file is   *)
(* named). It is the model of                                              *)
(* docs/research/trials/r12-process/tla-cell-model/ brought up to date:    *)
(* same style, same granularity, same property names where they still     *)
(* make sense.                                                             *)
(*                                                                         *)
(* What changed against the old model:                                     *)
(*  - SetNext is gone: NewCell gives the caller last + 1 (KERN_PUKARA_     *)
(*    CELLNEW), never twice. The next cell is not inherited at fork.       *)
(*  - The set of dying cells is gone: a per-process mark "dying"           *)
(*    (ps_celldying) and the counter "last" (cell_last).                   *)
(*  - The cap counts threads and what is being made (ps_cellpending,       *)
(*    here the threads in "forking" and "threading" of a process in a      *)
(*    cell); thread creation is split into check and commit like fork.     *)
(*  - The exec that enters refuses a process with children or orphans      *)
(*    (rule 16) or a group leader not alone in its session (rule 18), and  *)
(*    at its commit gives a session of its own, closes descriptors from 3  *)
(*    up and a kqueue, and clears a socket's SIGIO owner (rule 18).        *)
(*  - ptrace, ktrace and F_SETOWN answer ESRCH first for a process         *)
(*    outside the caller's cell; getppid answers 0 for a parent outside.   *)
(*  - Groups below MinGID are refused in a cell (rule 4).                  *)
(*                                                                         *)
(* Abstractions (each argued in results.md):                               *)
(*  - A process slot is used once: PIDs are not reused, and a dead slot    *)
(*    answers like an unused PID (zombies are not modelled; a zombie       *)
(*    child would make the kernel refuse more entries, not fewer).         *)
(*  - Credentials belong to the process (see the old model).               *)
(*  - A system call is one step, except fork, thread creation and exec,    *)
(*    which are split where the kernel checks and commits at different     *)
(*    times. Failures after the check go back to a state reachable         *)
(*    without the check, so they are left out.                             *)
(*  - Signals are modelled by their answer, except the SIGKILLs that the   *)
(*    cell code itself sends, and the one exit1() sends to the processes   *)
(*    its caller was tracing: the field "killed" (pending SIGKILL).        *)
(*  - A process holds at most one descriptor (fdk, fdlow, fdown); its      *)
(*    SIGIO owner (or the process a kqueue watches) belongs to it. A file  *)
(*    shared with another process after the fork is not modelled.          *)
(*  - A session is named by its leader, or HostSess for the session of     *)
(*    the host's login; a session leader is its process group leader       *)
(*    (setpgid is not modelled). Terminals as controlling terminals are    *)
(*    not modelled; a terminal is only a descriptor kind.                  *)
(*  - ktf[q] is the file q is traced into (one of KtrFiles), ktr[q] the    *)
(*    process recorded as having set it (ps_traceby, ps_tracebystart:     *)
(*    a slot is used once, so the slot is that identity); kused[p] the    *)
(*    trace files p has named. The trace and its setter are inherited at  *)
(*    fork (ktrace -i, the worst case).                                    *)
(*  - kf[p] is a trace file p holds open as one of descriptors 0 to 2     *)
(*    (stage1-gk, decision GL), kept across the exec that enters; kin[p]  *)
(*    (history, not kernel state) says it was held at that entry rather   *)
(*    than opened by its path inside the cell afterwards.                 *)
(*  - There is one terminal (stage1-gn, decision GN), tt: the session      *)
(*    that controls it (t_session) and its foreground group (t_pgrp,      *)
(*    named by a process of that group). A descriptor of kind "tty" is   *)
(*    that terminal (either side of a pseudo-terminal, or the console).  *)
(*                                                                         *)
(* Since 2026-12-13 runs of this model are played against the kernel       *)
(* (replay/README.md). What that changed here, each where the kernel did   *)
(* something else than the model:                                          *)
(*  - sugid and sugidx (PS_SUGID, PS_SUGIDEXEC): a process that has set    *)
(*    an ID since its exec, or whose IDs differed at it, is refused to     *)
(*    another user's kill, ktrace and ptrace where the model let them      *)
(*    through.                                                             *)
(*  - ptrace(PT_ATTACH) follows the kernel's tests in the kernel's order:  *)
(*    any descendant may be attached to, not only a child (the model       *)
(*    refused what the kernel allows); an ancestor, which a tracer is,     *)
(*    may not.                                                             *)
(*  - A kqueue is not inherited at fork.                                   *)
(*  - The exit of a tracer sends SIGKILL to what it traced.                *)
(* The same day the model was read against the kernel source by a reader   *)
(* that took no part in writing it, for the steps no played run reaches.   *)
(* Three places allowed more than the kernel does:                         *)
(*  - A traced process that execs a set-ID program gets no IDs from it     *)
(*    (proc_cansugid(), kern_prot.c).                                      *)
(*  - A set-ID exec ends the process's ktrace unless root set it           *)
(*    (kern_exec.c).                                                       *)
(*  - ktroot[q] (KTRFAC_ROOT): a trace root set is closed to every caller  *)
(*    but root (ktrcanset()); it is inherited at fork with the trace.      *)
(* A second reading, of the project's own rules, found one more:          *)
(*  - A session that controls the terminal does not enter, whichever       *)
(*    descriptor the terminal is (cell_session_alone()); the model had     *)
(*    let it in when the terminal was not among descriptors 0 to 2, and    *)
(*    the process was then in a cell with the terminal still its own.      *)
(* Not modelled there: a descriptor table shared between processes (the    *)
(* other case of proc_cansugid()), and a file system mounted nosuid.       *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets, TLC

CONSTANTS
    Procs,          \* process slots (strings)
    Cells,          \* the cell numbers the counter can give out: 1..N
    UIDs, GIDs,     \* abstract user and group IDs: 0 root, 2 kmem, 1000 a user
    PrivGroups,     \* groups that give power over the system: {0, 2}
    MinGID,         \* PUKARA_CELL_MINGID (1000); M10 sets 1 (only group 0 refused)
    GroupSets,      \* the supplementary group sets setgroups(2) may install
    ExecFiles,      \* programs exec may run: "plain", "suid0", "sgid0", "sgid2"
    MaxThreads,     \* most threads in one process (OpenBSD's maxthread)
    InitCap,        \* cell_maxproc at boot (256)
    InitProcs,      \* the processes at the start, a function on Procs
    InitLast,       \* cell_last at the start
    Immortal,       \* slots that never exit (host root's kctl, for P7L)
    Actions,        \* the actions this configuration runs
    KillTarget,     \* the cell P7L is about
    NoProc,         \* "no process"
    InitProc,       \* PID 1, init: cell 0, never exits
    HostSess,       \* the session of the host's login (led by no slot)
    KtrFiles,       \* ktrace files, by name
    SingleThread,   \* sys_execve: single_thread_set() before the check (M1: FALSE)
    ForkChildKill,  \* fork1: cell_fork_child() kills (M2: FALSE)
    ExecDyingKill,  \* cell_exec_commit(): SIGKILL for a marked process (M3: FALSE)
    Mutation        \* "none", or the one guard removed (results.md, M4..M13)

VARIABLES
    pr,     \* pr[p]: one process slot (record below)
    last,   \* cell_last: the last cell number given out
    cap,    \* cell_maxproc
    used,   \* history, not kernel state: the cells some process has had
    kc,     \* history, not kernel state: the cells cell_kill() was run on
    tt      \* the one terminal: [sess: t_session, pg: t_pgrp], NoProc if none

vars == <<pr, last, cap, used, kc, tt>>

MaxCell == Cardinality(Cells)
FdKinds == {"none", "sock", "tty", "kq"}

Rec == [st        : {"unborn", "alive", "dead"},
        cell      : {0} \cup Cells,              \* ps_cell
        next      : {0} \cup Cells,              \* ps_cellnext
        dying     : BOOLEAN,                     \* ps_celldying
        uid       : UIDs \X UIDs \X UIDs,        \* real, effective, saved
        gid       : GIDs \X GIDs \X GIDs,        \* real, effective, saved
        groups    : SUBSET GIDs,                 \* supplementary groups
        nthr      : 0..MaxThreads,               \* ps_threadcnt
        forking   : 0..MaxThreads,               \* threads between ForkCheck and ForkCommit
        threading : 0..MaxThreads,               \* threads between ThreadCheck and ThreadCommit
        execing   : BOOLEAN,                     \* a thread between ExecCheck and ExecCommit
        efile     : ExecFiles,                   \* ... running this program
        estrip    : BOOLEAN,                     \* ... with its set-ID bits ignored
        parent    : Procs \cup {InitProc},       \* ps_pptr (the tracer while traced)
        opp       : Procs \cup {InitProc, NoProc}, \* ps_opptr: the parent before a trace
        tracer    : Procs \cup {NoProc},
        killed    : BOOLEAN,                     \* SIGKILL pending
        sess      : Procs \cup {HostSess},       \* the session, named by its leader
        fdk       : FdKinds,                     \* its one descriptor: kind
        fdlow     : BOOLEAN,                     \* ... among 0 to 2
        fdown     : Procs \cup {NoProc},         \* ... SIGIO owner, or what a kqueue watches
        ktf       : {"none"} \cup KtrFiles,       \* the file its ktrace goes to
        ktr       : Procs \cup {NoProc},         \* ps_traceby: who set that trace
        ktroot    : BOOLEAN,                     \* KTRFAC_ROOT: root set (or added to) it
        kused     : SUBSET KtrFiles,             \* the trace files it has named
        kf        : {"none"} \cup KtrFiles,       \* a trace file it holds as fd 0..2 (GL)
        kin       : BOOLEAN,                     \* history: kf was held at its entry
        sugid     : BOOLEAN,                     \* PS_SUGID: an ID set since the last exec
        sugidx    : BOOLEAN]                     \* PS_SUGIDEXEC: the last exec found IDs that differ

TypeOK == /\ pr \in [Procs -> Rec]
          /\ last \in 0..MaxCell
          /\ cap \in 1..InitCap
          /\ used \subseteq Cells
          /\ kc \subseteq Cells
          /\ tt \in [sess : Procs \cup {HostSess, NoProc}, pg : Procs \cup {NoProc}]

-----------------------------------------------------------------------------
(* Helpers, each a function of the kernel *)

RECURSIVE SumOver(_, _)
SumOver(f, S) == IF S = {} THEN 0
                 ELSE LET x == CHOOSE y \in S : TRUE IN f[x] + SumOver(f, S \ {x})

Alive(p) == pr[p].st = "alive"
Unborn == {p \in Procs : pr[p].st = "unborn"}
Euid(p) == pr[p].uid[2]
UIDsOf(p) == {pr[p].uid[1], pr[p].uid[2], pr[p].uid[3]}
GIDsOf(p) == {pr[p].gid[1], pr[p].gid[2], pr[p].gid[3]}

\* The processes and threads of cell c on allprocess.
Count(c) == Cardinality({p \in Procs : Alive(p) /\ pr[p].cell = c})
Threads(c) == SumOver([p \in Procs |-> IF Alive(p) /\ pr[p].cell = c THEN pr[p].nthr ELSE 0], Procs)
\* cell_population(): ps_threadcnt + ps_cellpending of each process of c.
\* ps_cellpending is raised by cell_fork_allowed() for a process in a cell
\* and given back by cell_fork_child() / cell_pending_done(); here it is
\* forking + threading. M7 ("NoPending") counts threads only.
Pending(p) == IF Mutation = "NoPending" THEN 0 ELSE pr[p].forking + pr[p].threading
Pop(c) == SumOver([p \in Procs |-> IF Alive(p) /\ pr[p].cell = c
                                   THEN pr[p].nthr + Pending(p) ELSE 0], Procs)
InFlightForks == SumOver([p \in Procs |-> pr[p].forking], Procs)

\* suser() (kern_prot.c): never in a cell.
SUser(p) == pr[p].cell = 0 /\ Euid(p) = 0
\* pukara_privileged(): suser() and cell 0.
Privileged(p) == SUser(p) /\ pr[p].cell = 0
\* cell_visible().
Visible(p, q) == pr[p].cell = 0 \/ pr[p].cell = pr[q].cell
\* cell_after_exec().
AfterExec(p) == IF pr[p].cell # 0 THEN pr[p].cell ELSE pr[p].next

\* inferior() (kern_proc.c): q is p, or p is reached from q by ps_pptr
\* before init is. (A traced process hangs under its tracer.)
RECURSIVE InferiorN(_, _, _)
InferiorN(q, p, n) == IF q = p THEN TRUE
                      ELSE IF n = 0 \/ q \notin Procs THEN FALSE
                      ELSE InferiorN(pr[q].parent, p, n - 1)
Inferior(q, p) == InferiorN(q, p, Cardinality(Procs))

\* ps_children and ps_orphans (kern_exit.c process_reparent()).
Children(p) == {q \in Procs : Alive(q) /\ pr[q].parent = p}
Orphans(p) == {q \in Procs : Alive(q) /\ pr[q].opp = p /\ pr[q].parent # p}
\* cell_session_alone(): p leads its session, no other process is in it,
\* and it controls no terminal (s_ttyvp, s_ttyp), whichever descriptor
\* the terminal is. M21 ("NoTtySess") drops the terminal from it.
SessAlone(p) == /\ pr[p].sess = p /\ (tt.sess # p \/ Mutation = "NoTtySess")
                /\ \A q \in Procs : (q # p /\ Alive(q)) => pr[q].sess # p

\* GN: one of descriptors 0 to 2 is a terminal that a session controls
\* (t_session or t_pgrp set): cell_file_tty() in cell_exec_allowed().
TtyHeld(p) == pr[p].fdk = "tty" /\ pr[p].fdlow /\ (tt.sess # NoProc \/ tt.pg # NoProc)
\* cell_exec_allowed(): EPERM. M18 ("NoTtyCheck") drops GN's test.
CredRefused(p) == 0 \in UIDsOf(p) \/ \E g \in GIDsOf(p) \cup pr[p].groups : g < MinGID
EntryRefused(p) == /\ pr[p].cell = 0 /\ pr[p].next # 0
                   /\ \/ (Mutation # "NoAlone" /\ (Children(p) # {} \/ Orphans(p) # {}))
                      \/ (pr[p].sess = p /\ ~SessAlone(p))
                      \/ (Mutation # "NoTtyCheck" /\ TtyHeld(p))
ExecRefused(p) == AfterExec(p) # 0 /\ (CredRefused(p) \/ EntryRefused(p))
\* cell_fork_allowed(): EAGAIN. M4 and M5 let a process with a next cell fork.
ForkRefused(p) == IF pr[p].cell = 0
                  THEN pr[p].next # 0 /\ Mutation \notin {"InheritNext", "PendingFork"}
                  ELSE pr[p].dying \/ Pop(pr[p].cell) >= cap
Idle(p) == pr[p].nthr - pr[p].forking - pr[p].threading - (IF pr[p].execing THEN 1 ELSE 0)

\* A thread of p can begin a system call: p is alive, has an idle thread,
\* has no SIGKILL pending, and no other thread holds p single-threaded for
\* an exec.
CanStart(p) == /\ Alive(p)
               /\ ~pr[p].killed
               /\ Idle(p) >= 1
               /\ SingleThread => ~pr[p].execing

-----------------------------------------------------------------------------
(* Answers to queries from p about q; a query changes no state *)

\* cansignal() in kern_sig.c: the cell test first, then root, itself, or
\* matching user IDs; for a process that has set an ID since its exec
\* (PS_SUGID) only its real ID counts (this is kill(pid, 0); the signals
\* such a process cannot be sent at all are not modelled). sys_kill()
\* answers ESRCH when cell_visible() fails.
CanSignal(p, q) == \/ p = q
                   \/ Euid(p) = 0
                   \/ IF pr[q].sugid
                      THEN pr[q].uid[1] \in {pr[p].uid[1], pr[p].uid[2]}
                      ELSE {pr[p].uid[1], pr[p].uid[2]} \cap {pr[q].uid[1], pr[q].uid[3]} # {}
SignalAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                   ELSE IF ~Visible(p, q) THEN "ESRCH"
                   ELSE IF ~CanSignal(p, q) THEN "EPERM" ELSE "OK"
\* ptrace(PT_ATTACH): ptrace_ctrl() (sys_process.c): the cell test after
\* the target is found, for every request; then, in the kernel's order,
\* (1) itself, (2) system process (none here), (3) already traced, (4) in
\* exec, (5) another real user ID, or IDs set since its exec or found to
\* differ at it (PS_SUGID, PS_SUGIDEXEC), unless root, (5.5) not a
\* descendant (kern.global_ptrace = 0), unless root, (6) init (not a
\* slot), (7) an ancestor of the caller, which a tracer is.
AttachAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                   ELSE IF ~Visible(p, q) THEN "ESRCH"
                   ELSE IF q = p THEN "EINVAL"
                   ELSE IF pr[q].tracer # NoProc THEN "EBUSY"
                   ELSE IF pr[q].execing THEN "EAGAIN"
                   ELSE IF ~SUser(p) /\ (pr[p].uid[1] # pr[q].uid[1] \/ pr[q].sugid \/ pr[q].sugidx)
                        THEN "EPERM"
                   ELSE IF ~SUser(p) /\ ~Inferior(q, p) THEN "EPERM"
                   ELSE IF Inferior(p, q) THEN "EINVAL"
                   ELSE "OK"
\* process_checktracestate(): ESRCH outside the cell first, then not traced
\* EPERM, traced by another EBUSY.
TraceState(p, q) == IF ~Visible(p, q) THEN "ESRCH"
                    ELSE IF pr[q].tracer = NoProc THEN "EPERM"
                    ELSE IF pr[q].tracer # p THEN "EBUSY" ELSE "OK"
\* PT_CONTINUE, PT_STEP, PT_KILL, PT_DETACH and the state requests:
\* ptrace_ctrl()'s cell test, then process_checktracestate().
ControlAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                    ELSE IF ~Visible(p, q) THEN "ESRCH" ELSE TraceState(p, q)
\* Memory and registers: process_checktracestate(), then
\* process_checkioperm(), both with the cell test first.
MemAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                ELSE IF TraceState(p, q) # "OK" THEN TraceState(p, q)
                ELSE IF ~Visible(p, q) THEN "ESRCH" ELSE "OK"
\* ktrace(2) of one PID: doktrace() answers ESRCH outside the cell, then
\* ktrops() -> ktrcanset() (kern_ktrace.c).
KtrCanset(p, q) == /\ Visible(p, q)
                   /\ \/ Euid(p) = 0
                      \/ /\ Euid(p) = pr[q].uid[1] /\ pr[q].uid[1] = pr[q].uid[3]
                         /\ pr[p].gid[1] = pr[q].gid[1] /\ pr[q].gid[1] = pr[q].gid[3]
                         /\ ~pr[q].ktroot
                         /\ ~pr[q].sugid
KtraceAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                   ELSE IF ~Visible(p, q) THEN "ESRCH"
                   ELSE IF ~KtrCanset(p, q) THEN "EPERM" ELSE "OK"
\* fcntl(F_SETOWN) to one PID: sigio_setown() (kern_sig.c): ESRCH outside
\* the cell, then OpenBSD's session test (EPERM).
SetownAns(p, q) == IF ~Alive(q) THEN "ESRCH"
                   ELSE IF ~Visible(p, q) THEN "ESRCH"
                   ELSE IF pr[q].sess # pr[p].sess THEN "EPERM" ELSE "OK"
\* kern.proc: sysctl_doproc() lists q to p only if cell_visible().
Listed(p, q) == Alive(q) /\ Visible(p, q)
\* The parent ID p is told for q: sys_getppid() (q = p) and fill_kproc()
\* (kern_sysctl.c), through cell_ppid(). "zero" stands for the answer 0,
\* "no parent you can see" (a string, as process slots are strings).
\* M9 ("PpidPlain") gives the parent as it is.
PpidAns(p, q) == LET par == pr[q].parent IN
                 IF \/ Mutation = "PpidPlain"
                    \/ pr[p].cell = 0
                    \/ par = InitProc
                    \/ pr[par].cell = pr[p].cell
                 THEN par ELSE "zero"

-----------------------------------------------------------------------------
(* Actions *)

\* The cell's threads and those being made, whatever the mutation: what
\* CapTest measures.
TruePop(c) == SumOver([p \in Procs |-> IF Alive(p) /\ pr[p].cell = c
                                       THEN pr[p].nthr + pr[p].forking + pr[p].threading
                                       ELSE 0], Procs)

\* fork1() (kern_fork.c): cell_fork_allowed(), after the other limits and
\* before fork1 can sleep in uvm_uarea_alloc(); for a process in a cell it
\* raises ps_cellpending. A free slot is kept for every fork in flight.
ForkCheck(p) ==
    /\ "Fork" \in Actions
    /\ CanStart(p)
    /\ ~ForkRefused(p)
    /\ Cardinality(Unborn) > InFlightForks
    /\ pr' = [pr EXCEPT ![p].forking = @ + 1]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* process_new() copies ps_startcopy..ps_endcopy, which holds ps_cell, and
\* zeroes ps_startzero..ps_endzero, which holds ps_cellnext, ps_celldying
\* and ps_cellpending (sys/sys/proc.h); the child joins its parent's
\* process group and session, shares its descriptors (not a kqueue:
\* fdcopy() in kern_descrip.c leaves it out), inherits its ktrace and
\* PS_SUGID and PS_SUGIDEXEC.
\* Then, with the kernel lock held, cell_fork_child() gives back the
\* parent's ps_cellpending and, if the parent is marked, marks the child
\* and sends it SIGKILL. M4 ("InheritNext") copies the next cell.
ForkCommit(p) ==
    /\ "Fork" \in Actions
    /\ Alive(p)
    /\ pr[p].forking >= 1
    /\ Unborn # {}
    /\ LET c == CHOOSE x \in Unborn : TRUE
           kill == ForkChildKill /\ pr[p].cell # 0 /\ pr[p].dying
       IN pr' = [pr EXCEPT ![p].forking = @ - 1,
                           ![c] = [st |-> "alive", cell |-> pr[p].cell,
                                   next |-> IF Mutation = "InheritNext" THEN pr[p].next ELSE 0,
                                   dying |-> kill,
                                   uid |-> pr[p].uid, gid |-> pr[p].gid,
                                   groups |-> pr[p].groups, nthr |-> 1, forking |-> 0,
                                   threading |-> 0,
                                   execing |-> FALSE, efile |-> "plain", estrip |-> FALSE,
                                   parent |-> p, opp |-> NoProc, tracer |-> NoProc,
                                   killed |-> kill, sess |-> pr[p].sess,
                                   fdk |-> IF pr[p].fdk = "kq" THEN "none" ELSE pr[p].fdk,
                                   fdlow |-> pr[p].fdk # "kq" /\ pr[p].fdlow,
                                   fdown |-> IF pr[p].fdk = "kq" THEN NoProc ELSE pr[p].fdown,
                                   ktf |-> pr[p].ktf,
                                   ktr |-> pr[p].ktr, ktroot |-> pr[p].ktroot,
                                   kused |-> pr[p].kused,
                                   kf |-> pr[p].kf, kin |-> pr[p].kin,
                                   sugid |-> pr[p].sugid, sugidx |-> pr[p].sugidx]]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* __tfork(2) -> thread_fork() (kern_fork.c): cell_fork_allowed() before
\* uvm_uarea_alloc() can sleep ...
ThreadCheck(p) ==
    /\ "ThreadNew" \in Actions
    /\ CanStart(p)
    /\ pr[p].nthr + pr[p].threading < MaxThreads
    /\ ~ForkRefused(p)
    /\ pr' = [pr EXCEPT ![p].threading = @ + 1]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* ... and cell_pending_done() once ps_threadcnt counts the new thread.
ThreadCommit(p) ==
    /\ "ThreadNew" \in Actions
    /\ Alive(p)
    /\ pr[p].threading >= 1
    /\ pr' = [pr EXCEPT ![p].threading = @ - 1, ![p].nthr = @ + 1]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* sys_execve() (kern_exec.c): single_thread_set(SINGLE_UNWIND |
\* SINGLE_DEEP) waits until every other thread is parked, those asleep in
\* fork1() or thread_fork() included; PS_INEXEC is set; then
\* cell_exec_allowed(): IDs (rule 4), and for an exec that enters,
\* children and orphans (rule 16) and the session (rule 18); check_exec()
\* ignores set-ID bits when cell_after_exec() is not 0. M20 ("NoStrip")
\* leaves them.
ExecCheck(p, f) ==
    /\ "Exec" \in Actions
    /\ CanStart(p)
    /\ ~pr[p].execing
    /\ SingleThread => (pr[p].forking = 0 /\ pr[p].threading = 0)
    /\ ~ExecRefused(p)
    /\ pr' = [pr EXCEPT ![p].execing = TRUE, ![p].efile = f, ![p].estrip = (AfterExec(p) # 0 /\ Mutation # "NoStrip")]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* Past the point of no return: single_thread_set(SINGLE_EXIT), then
\* cell_exec_commit(): for an exec that enters, cell_exec_shed() (a
\* session of its own unless it leads one alone; descriptors from 3 up
\* closed; among 0 to 2 a kqueue closed and the SIGIO owner of a socket or
\* pipe cleared; a terminal's owner stays), ps_cell = ps_cellnext, SIGKILL
\* if marked; ps_cellnext = 0 for every exec. Then the set-ID change and
\* the saved IDs set to the effective ones. PS_SUGIDEXEC is set if the IDs
\* differed before this exec or the program is set-ID, else cleared;
\* PS_SUGID is set for a set-ID program, else cleared. A traced process
\* gets nothing from a set-ID program (proc_cansugid()): its bits count as
\* not there. A set-ID exec ends the process's own ktrace unless root set
\* it. M11 ("NoSession") keeps the session, M12 ("NoShed") the descriptor.
ExecCommit(p) ==
    /\ "Exec" \in Actions
    /\ Alive(p)
    /\ pr[p].execing
    /\ pr[p].forking = 0 /\ pr[p].threading = 0
    /\ LET enter == pr[p].cell = 0 /\ pr[p].next # 0
           newcell == IF enter THEN pr[p].next ELSE pr[p].cell
           shed == enter /\ Mutation # "NoShed"
           \* GN's second look (e2fa94b): a terminal among 0 to 2 that a
           \* session took while exec slept is closed and the process killed
           \* (logged). M19 ("NoTtyRecheck") drops it.
           ttykill == shed /\ Mutation # "NoTtyRecheck" /\ TtyHeld(p)
           close == shed /\ (~pr[p].fdlow \/ pr[p].fdk = "kq" \/ ttykill)
           clear == shed /\ pr[p].fdlow /\ pr[p].fdk = "sock"
           setid == pr[p].efile # "plain" /\ ~pr[p].estrip /\ pr[p].tracer = NoProc
           e == IF pr[p].efile = "suid0" /\ setid THEN 0 ELSE pr[p].uid[2]
           g == IF pr[p].efile = "sgid0" /\ setid THEN 0
                ELSE IF pr[p].efile = "sgid2" /\ setid THEN 2
                ELSE pr[p].gid[2]
           ktend == setid /\ ~pr[p].ktroot
           differ == \/ pr[p].uid[2] # pr[p].uid[1] \/ pr[p].uid[2] # pr[p].uid[3]
                     \/ pr[p].gid[2] # pr[p].gid[1] \/ pr[p].gid[2] # pr[p].gid[3]
           pp == [pr EXCEPT ![p].cell = newcell,
                              ![p].sugid = setid,
                              ![p].sugidx = setid \/ differ,
                              ![p].next = 0,
                              ![p].killed = @ \/ (enter /\ ExecDyingKill /\ pr[p].dying) \/ ttykill,
                              ![p].sess = IF enter /\ Mutation # "NoSession" THEN p ELSE @,
                              ![p].fdk = IF close THEN "none" ELSE @,
                              ![p].fdlow = IF close THEN FALSE ELSE @,
                              ![p].fdown = IF close \/ clear THEN NoProc ELSE @,
                              ![p].uid = <<@[1], e, e>>,
                              ![p].gid = <<@[1], g, g>>,
                              ![p].nthr = 1,
                              ![p].execing = FALSE, ![p].efile = "plain", ![p].estrip = FALSE,
                              ![p].ktf = IF ktend THEN "none" ELSE @,
                              ![p].ktr = IF ktend THEN NoProc ELSE @,
                              ![p].kin = IF enter THEN @ \/ pr[p].kf # "none" ELSE @]
           \* ktrclearstarted() (kern_ktrace.c), from cell_exec_shed(): every
           \* trace p set on another process ends; p's own stays. M14
           \* ("NoKtrClear") leaves them.
           clr == shed /\ Mutation # "NoKtrClear"
           \* GL: ktrclearvnode() (kern_ktrace.c), from cell_exec_shed(), for a
           \* vnode p keeps among 0 to 2: every trace into that file ends, of
           \* any process (p's own included), whoever set it. M17
           \* ("NoKtrVnode") leaves them.
           kv == IF shed /\ Mutation # "NoKtrVnode" THEN pr[p].kf ELSE "none"
       IN /\ pr' = [q \in Procs |->
                      IF pp[q].ktf # "none"
                         /\ ((clr /\ q # p /\ pp[q].ktr = p) \/ (kv # "none" /\ pp[q].ktf = kv))
                      THEN [pp[q] EXCEPT !.ktf = "none", !.ktr = NoProc, !.ktroot = FALSE]
                      ELSE pp[q]]
          /\ used' = IF enter THEN used \cup {newcell} ELSE used
    /\ UNCHANGED <<last, cap, kc, tt>>

\* kern.pukara.cellnew read: pukara_sysctl() KERN_PUKARA_CELLNEW:
\* privileged; ENOSPC (no step) once the counter is at its end; else
\* EBUSY (no step) if the process has more than one thread (ps_threadcnt),
\* ECANCELED if it is marked; else ps_cellnext = ++cell_last. With one
\* thread, the caller's, no fork or thread creation of the process can be
\* in flight (CanStart then gives forking = threading = 0). M13
\* ("NewCellReuse") gives the last number again; M15 ("NewCellThreads")
\* drops the thread test; M16 ("NewCellClearsMark") is the stage1-gb code:
\* no mark test, and the mark cleared.
NewCell(p) ==
    /\ "NewCell" \in Actions
    /\ CanStart(p)
    /\ Privileged(p)
    /\ Mutation = "NewCellThreads" \/ pr[p].nthr = 1
    /\ Mutation = "NewCellClearsMark" \/ ~pr[p].dying
    /\ LET v == IF Mutation = "NewCellReuse" /\ last > 0 THEN last ELSE last + 1
       IN /\ v \in Cells
          /\ last' = v
          /\ pr' = [pr EXCEPT ![p].next = v,
                              ![p].dying = IF Mutation = "NewCellClearsMark" THEN FALSE ELSE @]
    /\ UNCHANGED <<cap, used, kc, tt>>

\* setresuid(2): unprivileged, each new ID is one of the three present ones.
\* A call that changes an ID sets PS_SUGID; one that changes none returns
\* before that (kern_prot.c), so it is no step.
SetUid(p, r, e, s) ==
    /\ "SetCred" \in Actions
    /\ CanStart(p)
    /\ SUser(p) \/ {r, e, s} \subseteq UIDsOf(p)
    /\ <<r, e, s>> # pr[p].uid
    /\ pr' = [pr EXCEPT ![p].uid = <<r, e, s>>, ![p].sugid = TRUE]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* setresgid(2): the same rule for group IDs.
SetGid(p, r, e, s) ==
    /\ "SetCred" \in Actions
    /\ CanStart(p)
    /\ SUser(p) \/ {r, e, s} \subseteq GIDsOf(p)
    /\ <<r, e, s>> # pr[p].gid
    /\ pr' = [pr EXCEPT ![p].gid = <<r, e, s>>, ![p].sugid = TRUE]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* setgroups(2): suser() only. It sets PS_SUGID whatever the groups were.
SetGroups(p, G) ==
    /\ "SetCred" \in Actions
    /\ CanStart(p)
    /\ SUser(p)
    /\ G # pr[p].groups \/ ~pr[p].sugid
    /\ pr' = [pr EXCEPT ![p].groups = G, ![p].sugid = TRUE]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* kern.pukara.cellkill: pukara_sysctl() KERN_PUKARA_CELLKILL ->
\* cell_kill(): ESRCH (no step) for a number above cell_last; else every
\* process of the cell is marked and gets SIGKILL, and a host process
\* whose ps_cellnext is the cell is marked. M6 ("KillNoPending") does not
\* mark that process.
Kill(p, c) ==
    /\ "Kill" \in Actions
    /\ CanStart(p)
    /\ Privileged(p)
    /\ c \in 1..last
    /\ kc' = kc \cup {c}
    /\ pr' = [q \in Procs |->
                IF Alive(q) /\ pr[q].cell = c
                THEN [pr[q] EXCEPT !.dying = TRUE, !.killed = TRUE]
                ELSE IF Alive(q) /\ pr[q].cell = 0 /\ pr[q].next = c /\ Mutation # "KillNoPending"
                THEN [pr[q] EXCEPT !.dying = TRUE]
                ELSE pr[q]]
    /\ UNCHANGED <<last, cap, used, tt>>

\* kern.pukara.cellmaxproc write: only ever lowered.
LowerCap(p, v) ==
    /\ "LowerCap" \in Actions
    /\ CanStart(p)
    /\ Privileged(p)
    /\ v < cap
    /\ cap' = v
    /\ UNCHANGED <<pr, last, used, kc, tt>>

\* exit1() (kern_exit.c): voluntary, or the pending SIGKILL taken.
\* SINGLE_EXIT waits for threads asleep in fork1(), thread_fork() or an
\* exec. Children go to init; a tracee goes back to its parent before the
\* trace (process_untrace()) or to init, and is sent SIGKILL ("traced
\* processes are killed since their existence means someone is screwing
\* up", exit1()); the orphans' ps_opptr is cleared.
\* A trace the process set goes on (ktr kept; ktrclearstarted() compares
\* the start time, so a later process with the same ID is not taken for it).
Exit(p) ==
    /\ "Exit" \in Actions
    /\ Alive(p)
    /\ p \notin Immortal
    /\ pr[p].forking = 0 /\ pr[p].threading = 0 /\ ~pr[p].execing
    /\ pr' = [q \in Procs |->
                IF q = p THEN [pr[q] EXCEPT !.st = "dead", !.nthr = 0, !.tracer = NoProc,
                                            !.opp = NoProc]
                ELSE IF pr[q].tracer = p
                THEN [pr[q] EXCEPT !.parent = IF pr[q].opp \in Procs /\ pr[q].opp # p
                                              THEN pr[q].opp ELSE InitProc,
                                   !.opp = NoProc, !.tracer = NoProc,
                                   !.killed = @ \/ Alive(q)]
                ELSE [pr[q] EXCEPT !.parent = IF @ = p THEN InitProc ELSE @,
                                   !.opp = IF @ = p THEN NoProc ELSE @]]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* ptrace(PT_ATTACH) that succeeds: ps_opptr = ps_pptr, then
\* process_reparent() to the tracer (sys_process.c).
TraceAttach(p, q) ==
    /\ "Trace" \in Actions
    /\ CanStart(p)
    /\ AttachAns(p, q) = "OK"
    /\ pr' = [pr EXCEPT ![q].tracer = p, ![q].opp = pr[q].parent, ![q].parent = p]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* setsid(2): not for a process group leader (here: a session leader).
SetSid(p) ==
    /\ "Session" \in Actions
    /\ CanStart(p)
    /\ pr[p].sess # p
    /\ pr' = [pr EXCEPT ![p].sess = p]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* open(2), socket(2), kqueue(2): a descriptor, among 0 to 2 or not.
OpenFd(p, k, low) ==
    /\ "Fd" \in Actions
    /\ CanStart(p)
    /\ pr[p].fdk = "none"
    /\ pr' = [pr EXCEPT ![p].fdk = k, ![p].fdlow = low, ![p].fdown = NoProc]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* fcntl(F_SETOWN) on a socket or terminal that succeeds (sigio_setown()).
SetOwn(p, q) ==
    /\ "Fd" \in Actions
    /\ CanStart(p)
    /\ pr[p].fdk = "sock"
    /\ SetownAns(p, q) = "OK"
    /\ pr[p].fdown # q
    /\ pr' = [pr EXCEPT ![p].fdown = q]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* F_SETOWN (or TIOCSPGRP) on the terminal: ttioctl() (tty.c) asks that it
\* be the caller's controlling terminal (isctty()) and that q's group be in
\* that session; it sets t_pgrp. (Until stage1-gk the model let F_SETOWN on
\* a terminal through without the controlling-terminal test.)
TtySetPgrp(p, q) ==
    /\ "Fd" \in Actions
    /\ CanStart(p)
    /\ pr[p].fdk = "tty"
    /\ tt.sess = pr[p].sess
    /\ SetownAns(p, q) = "OK"
    /\ tt.pg # q
    /\ tt' = [tt EXCEPT !.pg = q]
    /\ UNCHANGED <<pr, last, cap, used, kc>>

\* TIOCSCTTY (tty.c): a session leader, whose session has no terminal yet,
\* makes the terminal it holds, which no session controls, its controlling
\* terminal; its group becomes the foreground group. The host's login
\* session, led by no slot, may take it through any of its processes
\* (its leader, the login shell, stands outside the model).
TakeCtty(p) ==
    /\ "Fd" \in Actions
    /\ CanStart(p)
    /\ pr[p].fdk = "tty"
    /\ tt.sess = NoProc
    /\ pr[p].sess \in {p, HostSess}
    /\ tt' = [sess |-> pr[p].sess, pg |-> p]
    /\ UNCHANGED <<pr, last, cap, used, kc>>

\* kevent(2) EVFILT_PROC on q: filt_procattach() (kern_event.c), with the
\* cell test.
KqWatch(p, q) ==
    /\ "Fd" \in Actions
    /\ CanStart(p)
    /\ pr[p].fdk = "kq"
    /\ Alive(q) /\ Visible(p, q)
    /\ pr[p].fdown # q
    /\ pr' = [pr EXCEPT ![p].fdown = q]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* ktrace(2) KTROP_SET of q into file f that succeeds: ktrops() records p
\* as the setter only if the file changes ("a request that adds to a
\* trace into the same file leaves the first one's name on it"). A
\* request of root marks the trace as root's (sys_ktrace(): suser()), and
\* the mark stays until the trace ends (ktrsettrace() adds bits).
KtraceStart(p, q, f) ==
    /\ "Ktrace" \in Actions
    /\ CanStart(p)
    /\ KtraceAns(p, q) = "OK"
    /\ pr[q].ktf # f \/ f \notin pr[p].kused \/ (SUser(p) /\ ~pr[q].ktroot)
    /\ pr' = [pr EXCEPT ![q].ktr = IF pr[q].ktf # f THEN p ELSE @,
                        ![q].ktf = f,
                        ![q].ktroot = @ \/ SUser(p),
                        ![p].kused = @ \cup {f}]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

\* open(2) of a trace file by its path, as one of descriptors 0 to 2 (so
\* an exec that enters keeps it). File permissions are not modelled: any
\* process may open any trace file. Opened inside a cell after entry, it
\* is the route GL does not close (kin stays FALSE).
KtrOpen(p, f) ==
    /\ "KtrFile" \in Actions
    /\ CanStart(p)
    /\ pr[p].kf = "none"
    /\ pr' = [pr EXCEPT ![p].kf = f, ![p].kin = FALSE]
    /\ UNCHANGED <<last, cap, used, kc, tt>>

Init == /\ pr = InitProcs
        /\ last = InitLast
        /\ cap = InitCap
        /\ used = {pr[p].cell : p \in {q \in Procs : InitProcs[q].st = "alive"}} \ {0}
        /\ kc = {}
        /\ tt = [sess |-> NoProc, pg |-> NoProc]

Next == \/ \E p \in Procs : \/ ForkCheck(p) \/ ForkCommit(p)
                            \/ ThreadCheck(p) \/ ThreadCommit(p)
                            \/ ExecCommit(p) \/ Exit(p) \/ NewCell(p) \/ SetSid(p)
        \/ \E p \in Procs, f \in ExecFiles : ExecCheck(p, f)
        \/ \E p \in Procs, r \in UIDs, e \in UIDs, s \in UIDs : SetUid(p, r, e, s)
        \/ \E p \in Procs, r \in GIDs, e \in GIDs, s \in GIDs : SetGid(p, r, e, s)
        \/ \E p \in Procs, G \in GroupSets : SetGroups(p, G)
        \/ \E p \in Procs, c \in Cells : Kill(p, c)
        \/ \E p \in Procs, v \in 1..InitCap : LowerCap(p, v)
        \/ \E p \in Procs : TakeCtty(p)
        \/ \E p \in Procs, q \in Procs : \/ TraceAttach(p, q) \/ SetOwn(p, q) \/ TtySetPgrp(p, q)
                                         \/ KqWatch(p, q)
        \/ \E p \in Procs, q \in Procs, f \in KtrFiles : KtraceStart(p, q, f)
        \/ \E p \in Procs, f \in KtrFiles : KtrOpen(p, f)
        \/ \E p \in Procs, k \in FdKinds \ {"none"}, low \in BOOLEAN : OpenFd(p, k, low)

Spec == Init /\ [][Next]_vars

\* For P7L: host root keeps killing KillTarget, and each process's forks,
\* thread creations and execs in flight finish and its pending SIGKILL is
\* taken. Fairness per process and Kill strongly fair, as the old model
\* found it must be.
LiveSpec == /\ Spec
            /\ SF_vars(\E p \in Procs : Kill(p, KillTarget))
            /\ \A p \in Procs : /\ WF_vars(ForkCommit(p))
                                /\ WF_vars(ThreadCommit(p))
                                /\ WF_vars(ExecCommit(p))
                                /\ WF_vars(pr[p].killed /\ Exit(p))

-----------------------------------------------------------------------------
(* Properties: the spec's "Invariants for the model", then the extensions *)

Born(c) == pr[c].st = "unborn" /\ pr'[c].st = "alive"
Enters(p) == Alive(p) /\ pr[p].cell = 0 /\ pr'[p].cell # 0

\* P1 Containment (action).
Containment == [][\A p \in Procs : pr[p].cell # 0 => pr'[p].cell = pr[p].cell]_vars

\* P2 Inheritance (action): a child gets its parent's cell, and next 0.
Inheritance == [][\A c \in Procs :
                    Born(c) => /\ pr'[c].cell = pr[pr'[c].parent].cell
                               /\ pr'[c].next = 0]_vars
\* P2 (second sentence) / G3: no child and no thread is made by a process
\* whose next is not 0.
PendingNoFork == [][/\ \A c \in Procs : Born(c) => pr[pr'[c].parent].next = 0
                    /\ \A p \in Procs : (Alive(p) /\ pr'[p].nthr > pr[p].nthr) => pr[p].next = 0]_vars

\* G1, G2 A number is given once (state): no two processes have the same
\* next that is not 0; no process has next = c once a process had cell = c.
NextUnique == \A p, q \in Procs : (p # q /\ Alive(p) /\ Alive(q) /\ pr[p].next # 0)
                                     => pr[p].next # pr[q].next
NextFresh == \A p \in Procs : (Alive(p) /\ pr[p].next # 0) => pr[p].next \notin used
\* G1 (action): an exec enters only a cell no process has had.
EnterOnce == [][\A p \in Procs : Enters(p) => pr'[p].cell \notin used]_vars

\* P3 No root (state), now also no group below MinGID.
NoRoot == \A p \in Procs : Alive(p) /\ pr[p].cell # 0 =>
              0 \notin UIDsOf(p) /\ 0 \notin GIDsOf(p) /\ 0 \notin pr[p].groups

\* P4 Authority (action), stated on the state it changes: a next cell
\* given, the counter raised, a mark set on a living process, a kill
\* recorded, or the cap changed, only with a privileged process there.
SomePrivileged == \E p \in Procs : Alive(p) /\ Privileged(p)
Authority == [][ /\ \A p \in Procs : (Alive(p) /\ pr'[p].next # pr[p].next /\ pr'[p].next # 0)
                                     => Privileged(p)
                 /\ last' # last => SomePrivileged
                 /\ \A p \in Procs : (Alive(p) /\ ~pr[p].dying /\ pr'[p].dying) => SomePrivileged
                 /\ kc' # kc => SomePrivileged
                 /\ cap' # cap => SomePrivileged ]_vars

\* P5 Visibility (state), one invariant per interface.
VisSignal  == \A p, q \in Procs : Alive(p) /\ p # q /\ SignalAns(p, q) = "OK" => Visible(p, q)
VisAttach  == \A p, q \in Procs : Alive(p) /\ AttachAns(p, q) = "OK" => Visible(p, q)
VisControl == \A p, q \in Procs : Alive(p) /\ ControlAns(p, q) = "OK" => Visible(p, q)
VisMem     == \A p, q \in Procs : Alive(p) /\ MemAns(p, q) = "OK" => Visible(p, q)
VisKtrace  == \A p, q \in Procs : Alive(p) /\ p # q /\ KtraceAns(p, q) = "OK" => Visible(p, q)
VisList    == \A p, q \in Procs : Alive(p) /\ Listed(p, q) => Visible(p, q)
\* P5 (the old violation, stated on the hold rather than the answer): no
\* living tracer traces a process it cannot see; no living parent or
\* parent-before-the-trace of q is in a cell q is not in.
TraceHold == \A q \in Procs : (Alive(q) /\ pr[q].tracer \in Procs /\ Alive(pr[q].tracer))
                                  => Visible(pr[q].tracer, q)
ChildHold == \A q \in Procs : Alive(q) =>
                /\ (pr[q].parent \in Procs /\ Alive(pr[q].parent)) => Visible(pr[q].parent, q)
                /\ (pr[q].opp \in Procs /\ Alive(pr[q].opp)) => Visible(pr[q].opp, q)
\* A1 Alone at entry (action): Exec's commit moves a process into a cell
\* only if it has no child, no orphan and traces nothing.
AloneAtEntry == [][\A p \in Procs : Enters(p) =>
                      /\ Children(p) = {} /\ Orphans(p) = {}
                      /\ \A q \in Procs : ~(Alive(q) /\ pr[q].tracer = p)]_vars

\* P6 A kill is final: a mark stays (action, the spec's sentence); every
\* live process of a killed cell is marked and has SIGKILL pending; every
\* host process whose next cell was killed is marked (state).
DyingStays == [][\A p \in Procs : (Alive(p) /\ pr[p].dying /\ pr'[p].st = "alive")
                                     => pr'[p].dying]_vars
DyingKilled == \A p \in Procs : Alive(p) /\ pr[p].cell \in kc => pr[p].killed /\ pr[p].dying
PendingMarked == \A p \in Procs : Alive(p) /\ pr[p].cell = 0 /\ pr[p].next \in kc => pr[p].dying

\* P7 Kill ends, safety form: a cell with processes, or given to a host
\* process, can be killed (cell_kill() accepts its number).
KillRoom == \A c \in Cells : (\E p \in Procs : Alive(p) /\ (pr[p].cell = c \/ pr[p].next = c))
                                 => c <= last

\* P7L Kill ends, liveness (with LiveSpec).
Empty(c) == \A p \in Procs : Alive(p) => pr[p].cell # c
KillEnds == <>[]Empty(KillTarget)

\* P8 Cap: it never rises (action); no cell holds more processes than the
\* cap (state); P8b: no step that adds a thread (a fork adds one too) to a
\* cell leaves it above the cap (action).
CapNeverRises == [][cap' <= cap]_vars
CapHolds == \A c \in Cells : Count(c) <= cap
\* The old CapAdd (kept for reference, no longer in any check): no step that
\* adds a thread leaves the cell above the cap. Reworded (results.md): a
\* fork or thread counts from its test on, so a cap lowered between test
\* and commit is rule 14's case, as P8-lower is.
CapAdd == [][\A c \in Cells : (Threads(c))' > Threads(c) => (Threads(c))' <= cap']_vars
\* P8b CapTest: no ForkCheck or ThreadCheck of a process in a cell passes
\* while that cell's threads plus those being made are at or above the cap.
CapTest == [][\A p \in Procs :
                (Alive(p) /\ pr[p].cell # 0
                 /\ pr'[p].forking + pr'[p].threading > pr[p].forking + pr[p].threading)
                    => TruePop(pr[p].cell) < cap]_vars

\* X1 No privileged group in a cell (state).
NoPrivGroup == \A p \in Procs : Alive(p) /\ pr[p].cell # 0 =>
                   (GIDsOf(p) \cup pr[p].groups) \cap PrivGroups = {}

\* X2 Threads of a cell within the cap (state); with those being made.
ThreadCap == \A c \in Cells : Threads(c) <= cap
PopCap == \A c \in Cells : Pop(c) <= cap

\* X3 For a caller in a cell, a process outside it answers as an unused PID.
Outside(p, q) == Alive(p) /\ pr[p].cell # 0 /\ Alive(q) /\ pr[q].cell # pr[p].cell
X3Kill    == \A p, q \in Procs : Outside(p, q) => SignalAns(p, q) = "ESRCH"
X3Attach  == \A p, q \in Procs : Outside(p, q) => AttachAns(p, q) = "ESRCH"
X3List    == \A p, q \in Procs : Outside(p, q) => ~Listed(p, q)
X3Ktrace  == \A p, q \in Procs : Outside(p, q) => KtraceAns(p, q) = "ESRCH"
X3Setown  == \A p, q \in Procs : Outside(p, q) => SetownAns(p, q) = "ESRCH"
X3Control == \A p, q \in Procs : Outside(p, q) => ControlAns(p, q) = "ESRCH"
X3Mem     == \A p, q \in Procs : Outside(p, q) => MemAns(p, q) = "ESRCH"

\* X4 No parent outside: what a process in a cell is told about the
\* parent of itself or of any process it may list is 0, init, or a process
\* of its own cell.
X4Ppid == \A p, q \in Procs : (Alive(p) /\ pr[p].cell # 0 /\ Listed(p, q)) =>
              LET a == PpidAns(p, q) IN
              \/ a = "zero" \/ a = InitProc
              \/ (a \in Procs /\ pr[a].cell = pr[p].cell)

\* X5 Rule 18: a process in a cell shares no session with a process
\* outside it; its descriptor's SIGIO owner, or what its kqueue watches,
\* is in its cell (socket and kqueue: X5Fd; terminal: X5Tty).
X5Sess == \A p, q \in Procs : (Alive(p) /\ pr[p].cell # 0 /\ Alive(q) /\ pr[q].sess = pr[p].sess)
                                  => pr[q].cell = pr[p].cell
FdHoldOf(kinds) == \A p \in Procs :
                      (Alive(p) /\ pr[p].cell # 0 /\ pr[p].fdk \in kinds
                       /\ pr[p].fdown \in Procs /\ Alive(pr[p].fdown))
                          => Visible(p, pr[p].fdown)
X5Fd  == FdHoldOf({"sock", "kq"})
\* X5Tty (GN with its second look, action): no process that runs a program
\* in a cell holds, from entry, a terminal a session controlled at entry:
\* an exec that enters with such a terminal kept among 0 to 2 leaves the
\* process without it and with SIGKILL pending. (Until stage1-gk, X5Tty was
\* FdHoldOf({"tty"}); on stage1-gn it was "free at commit".)
X5Tty == [][\A p \in Procs : (Enters(p) /\ TtyHeld(p))
                              => pr'[p].fdk # "tty" /\ pr'[p].killed]_vars
\* X5TtyCheck (action): what cell_exec_allowed() promises, at the moment
\* it runs: an ExecCheck that will enter a cell passes only if the kept
\* terminal, if any, is controlled by no session and has no foreground group.
X5TtyCheck == [][\A p \in Procs : (Alive(p) /\ ~pr[p].execing /\ pr'[p].execing
                                   /\ pr[p].cell = 0 /\ pr[p].next # 0
                                   /\ pr[p].fdk = "tty" /\ pr[p].fdlow)
                                   => tt.sess = NoProc /\ tt.pg = NoProc]_vars
\* X5TtyOwn (action): no process enters a cell as the leader of a session
\* that controls the terminal, whichever descriptor the terminal is (the
\* terminal part of cell_session_alone()). A process given a session at
\* entry gets one without a terminal.
X5TtyOwn == [][\A p \in Procs : Enters(p) => (tt.sess # p /\ tt'.sess # p)]_vars
\* X5TtyHold (state; what GN leaves open): a process in a cell that holds
\* the terminal finds it controlled by no session or by its own, and its
\* foreground group, if any, in its cell.
X5TtyHold == \A p \in Procs : (Alive(p) /\ pr[p].cell # 0 /\ pr[p].fdk = "tty") =>
                 /\ tt.sess \in {NoProc, pr[p].sess}
                 /\ (tt.pg \in Procs /\ Alive(tt.pg)) => Visible(p, tt.pg)

\* X6 Rule 18 (ktrclearstarted()): no process in a cell is the recorded
\* setter of a living trace of a process it cannot see. X6File: no process
\* in a cell has named the file a process it cannot see is traced into.
X6File == \A p, q \in Procs : (Alive(p) /\ pr[p].cell # 0 /\ Alive(q) /\ pr[q].ktf \in pr[p].kused)
                                 => Visible(p, q)
\* X6Entry (action): when p enters a cell, no process left outside it is
\* traced into a file p has named before (the traces ktrclearstarted() does
\* not end because p is not their recorded setter).
X6Entry == [][\A p \in Procs : Enters(p) =>
                 \A q \in Procs : (q # p /\ Alive(q) /\ pr'[q].ktf \in pr[p].kused)
                                   => pr'[q].cell = pr'[p].cell]_vars
\* (the old wording:) no process in a cell reads the ktrace of a
\* process it cannot see.
X6Ktr == \A q \in Procs : (Alive(q) /\ pr[q].ktr \in Procs /\ Alive(pr[q].ktr))
                              => Visible(pr[q].ktr, q)

\* X6Kept (action; GL): when p enters a cell holding a trace file as one of
\* descriptors 0 to 2, no process left outside the cell is traced into
\* that file, whoever set the trace.
X6Kept == [][\A p \in Procs : (Enters(p) /\ pr[p].kf # "none") =>
                \A q \in Procs : (q # p /\ Alive(q) /\ pr'[q].cell # pr'[p].cell)
                                  => pr'[q].ktf # pr[p].kf]_vars
\* X6Path (state; the route GL leaves open): no process in a cell holds,
\* opened by its path after entry, the file a process it cannot see is
\* traced into by a trace another process set.
X6Path == \A p, q \in Procs : (Alive(p) /\ pr[p].cell # 0 /\ pr[p].kf # "none" /\ ~pr[p].kin
                                 /\ Alive(q) /\ pr[q].ktf = pr[p].kf
                                 /\ pr[q].ktr \in Procs /\ pr[q].ktr # q)
                                 => Visible(p, q)
=============================================================================
