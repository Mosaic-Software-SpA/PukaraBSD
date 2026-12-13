---------------------------------- MODULE MC ----------------------------------
(***************************************************************************)
(* The configurations of CellModel: the processes each check starts with.  *)
(* Every initial state is reachable from one host root process by the      *)
(* steps named beside it, so starting there only shortens the search.      *)
(* cfg/NAME.cfg picks one of these with "InitProcs <- ...", and sets       *)
(* InitLast to the cells already given out.                                *)
(***************************************************************************)
EXTENDS CellModel

Root == [uid |-> <<0, 0, 0>>, gid |-> <<0, 0, 0>>, groups |-> {0}]
User == [uid |-> <<1000, 1000, 1000>>, gid |-> <<1000, 1000, 1000>>, groups |-> {1000}]

Live(cell, next, cred, nthr, parent, sess) ==
    [st |-> "alive", cell |-> cell, next |-> next, dying |-> FALSE,
     uid |-> cred.uid, gid |-> cred.gid, groups |-> cred.groups, nthr |-> nthr,
     forking |-> 0, threading |-> 0, execing |-> FALSE,
     efile |-> "plain", estrip |-> FALSE, parent |-> parent, opp |-> NoProc,
     tracer |-> NoProc, killed |-> FALSE, sess |-> sess,
     fdk |-> "none", fdlow |-> FALSE, fdown |-> NoProc, ktf |-> "none",
     ktr |-> NoProc, ktroot |-> FALSE, kused |-> {}, kf |-> "none", kin |-> FALSE,
     sugid |-> FALSE, sugidx |-> FALSE]
Free == [Live(0, 0, User, 0, InitProc, HostSess) EXCEPT !.st = "unborn"]
HostRoot(n) == Live(0, 0, Root, n, InitProc, HostSess)

\* A process p in cell c as a user: host root forks it, it calls setsid,
\* NewCell (c), setresgid, setgroups, setresuid to 1000, exec. Its session
\* is its own (setsid, or cell_exec_shed()).
InCell(p, c, nthr) == Live(c, 0, User, nthr, InitProc, p)
\* A host process p that was given cell c and will enter it at its next
\* exec: as above, without the exec (session: its own, from setsid).
Joiner(p, c, parent) == Live(0, c, User, 1, parent, p)

\* P3, M1, P2-thread: host root with two threads (the second made by __tfork).
OneRoot2 == "p1" :> HostRoot(2)
\* X1, M10: host root, one thread.
OneRoot1 == "p1" :> HostRoot(1)
\* P2-pending, M4, M5: host root with two threads and a free slot.
PendSys == ("p1" :> HostRoot(2)) @@ ("p2" :> Free)
\* P2-seq: the same with one thread.
PendSys1 == ("p1" :> HostRoot(1)) @@ ("p2" :> Free)
\* G-unique, M13: two host roots.
TwoRoots == ("p1" :> HostRoot(1)) @@ ("p2" :> HostRoot(1))
\* Bounded run of everything together (InitLast 1).
Broad == ("p1" :> HostRoot(1)) @@ ("p2" :> InCell("p2", 1, 1)) @@ ("p3" :> Free)
\* P6, M2, M3, M6: host root, a process in cell 1, a host process given
\* cell 2, a free slot (InitLast 2).
DyingSys == ("p1" :> HostRoot(1)) @@ ("p2" :> InCell("p2", 1, 1))
            @@ ("p3" :> Joiner("p3", 2, InitProc)) @@ ("p4" :> Free)
\* P6-renew: host root and a process in cell 1 (InitLast 1).
RenewSys == ("p1" :> HostRoot(1)) @@ ("p2" :> InCell("p2", 1, 1))
\* P5, A1, M8: host root and a host user process.
TraceSys == ("p1" :> HostRoot(1)) @@ ("p2" :> Live(0, 0, User, 1, InitProc, HostSess))
\* P5-orphan, M8b: p1, a host process that forked p2 (a host user), then
\* called setsid, asked for cell 1 and gave up root (InitLast 1); host
\* root p3 can trace p2, which makes p2 an orphan of p1.
OrphanSys == ("p1" :> Joiner("p1", 1, InitProc)) @@ ("p2" :> Live(0, 0, User, 1, "p1", HostSess))
             @@ ("p3" :> HostRoot(1))
\* P7, P7L-two: host root and one process in each of two cells (InitLast 2).
TwoCells == ("p1" :> HostRoot(1)) @@ ("p2" :> InCell("p2", 1, 1)) @@ ("p3" :> InCell("p3", 2, 1))
\* P7L-room: host root (immortal in the cfg), a host process given cell 1,
\* two free slots (InitLast 1).
LiveRoom == ("p1" :> HostRoot(1)) @@ ("p2" :> Joiner("p2", 1, InitProc))
            @@ ("p3" :> Free) @@ ("p4" :> Free)
\* P8: one process in cell 1 with one thread (control) or two (race).
CapSeq == ("p1" :> InCell("p1", 1, 1)) @@ ("p2" :> Free) @@ ("p3" :> Free)
CapRace == ("p1" :> InCell("p1", 1, 2)) @@ ("p2" :> Free) @@ ("p3" :> Free)
\* P8-exec: a full cell 1 and a host process given cell 2 (InitLast 2).
CapExec == ("p1" :> InCell("p1", 1, 1)) @@ ("p2" :> Joiner("p2", 2, InitProc))
\* P8-lower: host root and two processes in cell 1 (the second forked by
\* the first; its session is the first's).
CapLower == ("p1" :> HostRoot(1)) @@ ("p2" :> InCell("p2", 1, 1))
            @@ ("p3" :> Live(1, 0, User, 1, "p2", "p2"))
\* X2: one process in cell 1.
ThreadSys == "p1" :> InCell("p1", 1, 1)
\* X3: a process in cell 1, a host user process, host root.
OracleSys == ("p1" :> InCell("p1", 1, 1)) @@ ("p2" :> Live(0, 0, User, 1, InitProc, HostSess))
             @@ ("p3" :> HostRoot(1))
\* X4, M9: host root and its child, given cell 1 (InitLast 1).
PpidSys == ("p1" :> HostRoot(1)) @@ ("p2" :> Joiner("p2", 1, "p1"))
\* X5, X6, M11, M12: host root p1 (it will ask for a cell and enter) and
\* a host user process p2, both in the host's login session.
HoldSys == ("p1" :> HostRoot(1)) @@ ("p2" :> Live(0, 0, User, 1, InitProc, HostSess))

\* X6-inherit, X6-file, M14b: p1 was given cell 1 and gave up root (InitLast
\* 1), p2 a host user, p3 host root, p4 a free slot for p2's child.
KtrSys == ("p1" :> Joiner("p1", 1, InitProc)) @@ ("p2" :> Live(0, 0, User, 1, InitProc, HostSess))
          @@ ("p3" :> HostRoot(1)) @@ ("p4" :> Free)
\* X6-kept, X6-path, M17 (GL): p1 was given cell 1 and gave up root
\* (InitLast 1), p2 a host user, p3 host root (it can trace p2 into any
\* file). No free slot: fork is not needed for GL.
KeptSys == ("p1" :> Joiner("p1", 1, InitProc)) @@ ("p2" :> Live(0, 0, User, 1, InitProc, HostSess))
           @@ ("p3" :> HostRoot(1))

\* Depth bound for the run of everything together.
Depth12 == TLCGet("level") <= 12
=============================================================================
