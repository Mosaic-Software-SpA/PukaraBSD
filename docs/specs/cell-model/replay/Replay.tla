------------------------------- MODULE Replay -------------------------------
(***************************************************************************)
(* The cell model, made to write down runs that a test can play against    *)
(* the kernel (replay/README.md). It adds nothing to CellModel's rules:    *)
(* it takes a part of the model's steps, names each step it takes (act),   *)
(* and writes beside each state what the kernel must answer there (obs),   *)
(* worked out by the model's own definitions.                              *)
(*                                                                         *)
(* The part it takes is the runs one process at a time can make from user  *)
(* land:                                                                   *)
(*  - a fork, a thread creation or an exec that has passed its check       *)
(*    commits before anything else happens (in the kernel these are one    *)
(*    system call; the runs where something comes between are the model's  *)
(*    alone to check);                                                     *)
(*  - a process with a SIGKILL pending exits before anything else happens  *)
(*    (in the kernel it never returns to user land).                       *)
(* KqWatch is left out: what a kqueue watches cannot be asked from user    *)
(* land. LowerCap is left out: the kernel's cap only ever goes down, so    *)
(* one boot could play one run. The terminal and ktrace steps are not      *)
(* played yet.                                                             *)
(***************************************************************************)
EXTENDS MC, Sequences

CONSTANTS
    PSeq,       \* the process slots, in the order obs lists them
    RSetUid,    \* TRUE: setresuid and setresgid only to three equal IDs
    RDepth      \* the longest run, in steps

VARIABLES act, obs

rvars == <<pr, last, cap, used, kc, tt, act, obs>>

\* A root process whose groups are a user's (it needs only setresuid to be
\* let into a cell).
RootG == [uid |-> <<0, 0, 0>>, gid |-> <<1000, 1000, 1000>>, groups |-> {1000}]
\* Host root, a second root process with a user's groups, a free slot.
R3 == ("p1" :> HostRoot(1)) @@ ("p2" :> Live(0, 0, RootG, 1, InitProc, HostSess))
      @@ ("p3" :> Free)
\* The same with a host user process in the place of host root.
U3 == ("p1" :> Live(0, 0, User, 1, InitProc, HostSess))
      @@ ("p2" :> Live(0, 0, RootG, 1, InitProc, HostSess)) @@ ("p3" :> Free)
\* Two of them, host root and a free slot.
R4 == ("p1" :> HostRoot(1)) @@ ("p2" :> Live(0, 0, RootG, 1, InitProc, HostSess))
      @@ ("p3" :> Live(0, 0, RootG, 1, InitProc, HostSess)) @@ ("p4" :> Free)
\* Host root, one process in each of two cells, a free slot (InitLast 2).
C4 == ("p1" :> HostRoot(1)) @@ ("p2" :> InCell("p2", 1, 1)) @@ ("p3" :> InCell("p3", 2, 1))
      @@ ("p4" :> Free)
\* A host user, a process in cell 1, a free slot (InitLast 1).
D3 == ("p1" :> Live(0, 0, User, 1, InitProc, HostSess)) @@ ("p2" :> InCell("p2", 1, 1))
      @@ ("p3" :> Free)
\* A host process one exec away from its cell: it has asked for cell c and
\* given up root (so the kernel has PS_SUGID on it: it has not exec'd since).
\* JoinS leads a session of its own (setsid), JoinH is in the host's.
JoinS(p, c) == [Joiner(p, c, InitProc) EXCEPT !.sugid = TRUE]
JoinH(p, c) == [Live(0, c, User, 1, InitProc, HostSess) EXCEPT !.sugid = TRUE]
\* Host root, such a process, a free slot (InitLast 1).
J3 == ("p1" :> HostRoot(1)) @@ ("p2" :> JoinS("p2", 1)) @@ ("p3" :> Free)
H3 == ("p1" :> HostRoot(1)) @@ ("p2" :> JoinH("p2", 1)) @@ ("p3" :> Free)
\* The same with a child it forked before it asked (rule 16 refuses its
\* entry while the child lives), and a free slot (InitLast 1).
K4 == ("p1" :> HostRoot(1)) @@ ("p2" :> JoinS("p2", 1))
      @@ ("p3" :> Live(0, 0, User, 1, "p2", HostSess)) @@ ("p4" :> Free)
P3 == <<"p1", "p2", "p3">>
P4 == <<"p1", "p2", "p3", "p4">>

-----------------------------------------------------------------------------
(* What the kernel must answer to a request that the model does not let    *)
(* happen. "OK": the model lets it happen. "skip": the model stops for a   *)
(* reason the kernel does not have (its slots or cell numbers are used     *)
(* up), so the test does not ask.                                          *)

ForkAns(p) == IF ForkRefused(p) THEN "EAGAIN"
              ELSE IF Unborn = {} THEN "skip" ELSE "OK"
ThreadAns(p) == IF ForkRefused(p) THEN "EAGAIN"
                ELSE IF pr[p].nthr >= MaxThreads THEN "skip" ELSE "OK"
ExecAns(p) == IF ExecRefused(p) THEN "EPERM" ELSE "OK"
\* pukara_sysctl() KERN_PUKARA_CELLNEW, in the order of its tests.
NewCellAns(p) == IF ~Privileged(p) THEN "EPERM"
                 ELSE IF last + 1 \notin Cells THEN "skip"
                 ELSE IF pr[p].nthr # 1 THEN "EBUSY"
                 ELSE IF pr[p].dying THEN "ECANCELED" ELSE "OK"
\* KERN_PUKARA_CELLKILL for cell c.
KillAns(p, c) == IF ~Privileged(p) THEN "EPERM"
                 ELSE IF c > last THEN "ESRCH" ELSE "OK"
SetSidAns(p) == IF pr[p].sess = p THEN "EPERM" ELSE "OK"
\* An ID the process may not take, or "none" if it may take every one.
BadUid(p) == IF SUser(p) \/ UIDs \subseteq UIDsOf(p) THEN "none"
             ELSE CHOOSE u \in UIDs : u \notin UIDsOf(p)
BadGid(p) == IF SUser(p) \/ GIDs \subseteq GIDsOf(p) THEN "none"
             ELSE CHOOSE g \in GIDs : g \notin GIDsOf(p)
SetGroupsAns(p) == IF SUser(p) THEN "OK" ELSE "EPERM"

N == Len(PSeq)
ObsP(p) ==
    IF ~Alive(p) THEN <<p, pr[p].st>>
    ELSE <<p, "alive", pr[p].cell, pr[p].uid, pr[p].gid, pr[p].groups, pr[p].sess,
           pr[p].nthr,
           <<ForkAns(p), ThreadAns(p), ExecAns(p), NewCellAns(p), SetSidAns(p),
             SetGroupsAns(p), BadUid(p), BadGid(p)>>,
           [c \in 1..MaxCell |-> KillAns(p, c)],
           <<pr[p].fdk, pr[p].fdlow, pr[p].fdown>>,
           pr[p].tracer,
           [i \in 1..N |-> SignalAns(p, PSeq[i])],
           [i \in 1..N |-> AttachAns(p, PSeq[i])],
           [i \in 1..N |-> KtraceAns(p, PSeq[i])],
           [i \in 1..N |-> SetownAns(p, PSeq[i])],
           [i \in 1..N |-> IF Listed(p, PSeq[i]) THEN PpidAns(p, PSeq[i]) ELSE "hidden"],
           \* Not asked of the kernel: the test needs it to build the first state.
           pr[p].next>>
\* A state the test can look at: no system call is half done in it and no
\* process is about to die.
Quiet == \A p \in Procs : ~(pr[p].forking + pr[p].threading > 0 \/ pr[p].execing)
                           /\ ~(Alive(p) /\ pr[p].killed)
Obs == <<Quiet, last, cap, [i \in 1..N |-> ObsP(PSeq[i])]>>

-----------------------------------------------------------------------------
Mid(p) == pr[p].forking + pr[p].threading > 0 \/ pr[p].execing
Doomed(p) == Alive(p) /\ pr[p].killed
Did(a) == act' = a /\ obs' = Obs'

InitR == Init /\ act = <<"Init">> /\ obs = Obs

NextR ==
    IF \E p \in Procs : Mid(p)
    THEN \E p \in Procs :
           /\ Mid(p)
           /\ \/ ForkCommit(p) /\ Did(<<"ForkCommit", p, CHOOSE x \in Unborn : TRUE>>)
              \/ ThreadCommit(p) /\ Did(<<"ThreadCommit", p>>)
              \/ ExecCommit(p) /\ Did(<<"ExecCommit", p>>)
    ELSE IF \E p \in Procs : Doomed(p)
    THEN \E p \in Procs : Doomed(p) /\ Exit(p) /\ Did(<<"Die", p>>)
    ELSE
       \/ \E p \in Procs :
            \/ ForkCheck(p) /\ Did(<<"ForkCheck", p>>)
            \/ ThreadCheck(p) /\ Did(<<"ThreadCheck", p>>)
            \/ Exit(p) /\ Did(<<"Exit", p>>)
            \/ NewCell(p) /\ Did(<<"NewCell", p, last + 1>>)
            \/ SetSid(p) /\ Did(<<"SetSid", p>>)
       \/ \E p \in Procs, f \in ExecFiles : ExecCheck(p, f) /\ Did(<<"ExecCheck", p, f>>)
       \/ \E p \in Procs, r \in UIDs, e \in UIDs, s \in UIDs :
            /\ RSetUid => (r = e /\ e = s)
            /\ SetUid(p, r, e, s) /\ Did(<<"SetUid", p, r, e, s>>)
       \/ \E p \in Procs, r \in GIDs, e \in GIDs, s \in GIDs :
            /\ RSetUid => (r = e /\ e = s)
            /\ SetGid(p, r, e, s) /\ Did(<<"SetGid", p, r, e, s>>)
       \/ \E p \in Procs, G \in GroupSets : SetGroups(p, G) /\ Did(<<"SetGroups", p, G>>)
       \/ \E p \in Procs, c \in Cells : Kill(p, c) /\ Did(<<"Kill", p, c>>)
       \/ \E p \in Procs, q \in Procs :
            \/ TraceAttach(p, q) /\ Did(<<"TraceAttach", p, q>>)
            \/ SetOwn(p, q) /\ Did(<<"SetOwn", p, q>>)
       \/ \E p \in Procs, k \in {"sock", "kq"}, low \in BOOLEAN :
            OpenFd(p, k, low) /\ Did(<<"OpenFd", p, k, low>>)

SpecR == InitR /\ [][NextR]_rvars

DepthR == TLCGet("level") <= RDepth
\* The model's own properties hold on the runs replayed, too.
=============================================================================
