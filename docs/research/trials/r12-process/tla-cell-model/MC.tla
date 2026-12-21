---------------------------------- MODULE MC ----------------------------------
(***************************************************************************)
(* The configurations of CellModel: the processes each check starts with.  *)
(* Every initial state is reachable from one host root process by the      *)
(* steps named beside it, so starting there only shortens the search.      *)
(* cfg/NAME.cfg picks one of these with "InitProcs <- ...".                *)
(***************************************************************************)
EXTENDS CellModel

Root == [uid |-> <<0, 0, 0>>, gid |-> <<0, 0, 0>>, groups |-> {0}]
User == [uid |-> <<1000, 1000, 1000>>, gid |-> <<1000, 1000, 1000>>, groups |-> {1000}]

Live(cell, next, cred, nthr, parent) ==
    [st |-> "alive", cell |-> cell, next |-> next, uid |-> cred.uid, gid |-> cred.gid,
     groups |-> cred.groups, nthr |-> nthr, forking |-> 0, execing |-> FALSE,
     efile |-> "plain", estrip |-> FALSE, parent |-> parent, tracer |-> NoProc,
     killed |-> FALSE]
Free == [Live(0, 0, User, 0, InitProc) EXCEPT !.st = "unborn"]

\* A process in cell c as a user: fork from host root, SetNext(c), setresgid,
\* setgroups, setresuid to 1000, exec.
InCell(c, nthr) == Live(c, 0, User, nthr, InitProc)
\* A host process that will enter c at its next exec: as above, without the exec.
Joiner(c, parent) == Live(0, c, User, 1, parent)

\* P3, M1: host root with two threads (the second made by __tfork).
OneRoot2 == "p1" :> Live(0, 0, Root, 2, InitProc)
\* X1: host root, one thread.
OneRoot1 == "p1" :> Live(0, 0, Root, 1, InitProc)
\* Bounded run of everything together.
Broad == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> InCell(1, 1)) @@ ("p3" :> Free)
\* P6, M2, M3: host root, a process in cell 1, a host process named for
\* cell 1, a free slot.
DyingSys == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> InCell(1, 1))
            @@ ("p3" :> Joiner(1, InitProc)) @@ ("p4" :> Free)
\* P5: host root and a host user process.
TraceSys == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> Live(0, 0, User, 1, InitProc))
\* P7: host root and one process in each of two cells.
TwoCells == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> InCell(1, 1)) @@ ("p3" :> InCell(2, 1))
\* P7L with room in the table (p1 is immortal in the cfg).
LiveRoom == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> InCell(1, 1))
            @@ ("p3" :> Joiner(1, InitProc)) @@ ("p4" :> Free)
\* P7L where the table can fill (two cells, room for one).
LiveFull == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> InCell(1, 1))
\* P8: one process in cell 1 with one thread (control) or two (race).
CapSeq == ("p1" :> InCell(1, 1)) @@ ("p2" :> Free) @@ ("p3" :> Free)
CapRace == ("p1" :> InCell(1, 2)) @@ ("p2" :> Free) @@ ("p3" :> Free)
\* P8: a full cell and a host process named for it.
CapExec == ("p1" :> InCell(1, 1)) @@ ("p2" :> Joiner(1, InitProc))
\* P8: host root and two processes in cell 1.
CapLower == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> InCell(1, 1)) @@ ("p3" :> InCell(1, 1))
\* X2: one process in cell 1.
ThreadSys == "p1" :> InCell(1, 1)
\* X3: a process in cell 1, a host user process, host root.
OracleSys == ("p1" :> InCell(1, 1)) @@ ("p2" :> Live(0, 0, User, 1, InitProc))
             @@ ("p3" :> Live(0, 0, Root, 1, InitProc))
\* X4: host root and its child, named for cell 1.
PpidSys == ("p1" :> Live(0, 0, Root, 1, InitProc)) @@ ("p2" :> Joiner(1, "p1"))

\* Depth bound for the run of everything together. That run was stopped in
\* level 9 with 3.7 million distinct states and growing
\* (tlc/Broad-depth12-stopped.out); a complete run needs TLC_STATES (run-tlc.sh).
Depth12 == TLCGet("level") <= 12
=============================================================================
