# R4 option 2, "Two system partitions": results

Written 2026-12-04 from the logs only. Log paths are relative to the trial
directory (`build/trials/r4-ab`).

## The last run (U3a) did not finish

`build/logs/u3a.out` and `build/logs/abdrive-u3a-20261204T193637Z.txt` hold
only three driver lines (start 19:36:37Z, boot 1 at 19:36:45Z, `root on sd2a`
at 19:36:57Z). The console log
`build/logs/session-20261204T193637Z-u3a-1.console.log` stops at 19:37:11Z,
after rc reached `starting local daemons: cron`, and shows
`pukara: mode=enforce hashes=799 refused=0`. No test step ran after that. The
logs stop about 80 minutes before the session restart at about 21:00 UTC. They
do not show why the driver stopped. It may have been waiting until the restart
killed it, but nothing in the logs proves that.

## Settling runs, 2026-12-06

The four drivers were run again, detached, to the end. Logs: `notes/runs/*.log`
(transcripts and consoles under `build/logs/*20261206T02*`).

Two harness faults, fixed in this trial only (`tests/abdrive.py`, `tests/t-u4.py`):

1. `guest.tar_to_disk` stores every input file as uid/gid 0, so a bundle's
   `files/` differed from its own signed specs in owner alone, and the
   *genuine* update was refused ("check-sysctl.sh: gid (7, 0)",
   `notes/runs/try1/`). That made every positive control fail. Fix:
   `unpack_in` sets owners from each bundle's spec with `mtree -U`, as a real
   archive would.
2. Early-boot console lines end in `\r\r\n`; the driver's line pattern
   (`\r?\n`) never matched them, so no U4 cut fired. U4's c4/c5 patterns also
   named `sd1` (the guest's disk is `sd2`). Fixed; `start()` now powers off a
   guest that was left running (the lock error in try 1).

## Per test

| Test | Result | Evidence |
|---|---|---|
| F1 | PASS (as predicted): "loader boots sr0j:/bsd" and "root on sd1a"; boot.conf cannot select the root | `build/logs/abdrive-x1-explore-20261203T053536Z.txt`; `notes/progress.md` |
| F2 | PASS: securelevel 0 raw writes rc=0; securelevel 2 EPERM for `j` mounted and unmounted, for newfs and for the label | same |
| F3 | PASS (all outcomes as stated) | same |
| T0 | PASS (as predicted, and a weakness): `vexec.mode=off` written at securelevel 2 persists | same |
| A1 | PASS: securelevel 2, enforce, refused=0, all 920 flagged files listed | `build/logs/abdrive-s1-convert-20261203T104002Z.txt` (lines 116-120) |
| U1 | PASS: stage rc=0; check-and-switch boot ends by itself; then sequence=1, `check-sysctl.sh version 2`, `update probe v1`, the list verifies, check-immutable rc=0, enforce hashes=800 refused=0 | `notes/runs/u1u2u5.log` lines 34, 53, 67-98 |
| U2 | PASS: kernel "0.0-alphb", sequence=2, enforce, check-immutable rc=0, "release 2 confirmed" | `notes/runs/u1u2u5.log` lines 129-157 |
| U3a (1) | PASS. **The attacker can write the inactive system at securelevel 2**: root mounted `j`/`k` read-write, replaced `/bsd` and P-a, and set `schg` on the planted file (rc=0). **It is not booted**: early boot refused the switch and named `bsd` (hash) and `check-sysctl.sh`; release 0 and its kernel stayed, enforce refused=0, and the old P-a ran. Positive control: the genuine stage then switched (sequence=1, "release 1 confirmed") | `notes/runs/u3a.log` lines 26-28, 79-93, 98, 103-142 |
| U3a (2) | NOT RUN (the driver has no hand-written request step) | none |
| U3a (3) | NOT SHOWN: the label `dd` named `/dev/rsd1c`, the wrong disk ("Invalid argument", 0 bytes), so this is not an EPERM. F2 still shows EPERM for the label at securelevel 2. `pkr-ab swap` refuses ("runs only at securelevel 0"). Mechanism files, `/usr/pukara`, `/etc/pukara` and `rc.securelevel`: EPERM. `/var/pukara/ab` stays writable | `notes/runs/u3a.log` lines 31-54 |
| U3b, U3c | NOT RUN (not in this settling set) | none |
| U4 | FAIL (recovery, not integrity). c1 (cut 25 s into `stage`): the next boot is all old (release 0, enforce refused=0). But the inactive `k` then fails `fsck_ffs -p` ("UNEXPECTED INCONSISTENCY") at every boot, and the next `stage` cannot mount it read-write (rc=1). At securelevel 2 root cannot repair it, so **updates stay blocked until single-user maintenance**. c2-c5 BLOCKED by this: no request could be staged, so those cuts never hit their phases. Every boot is release 0, enforce | `notes/runs/u4.log` lines 14-22, 33-34, 47-52, 57, 113-134 |
| U5 | PASS: stage of bundle 1 and bundle 0 on release 2 refused ("not newer", rc=1); a hand-made request for release 1 is refused in early boot; release 2 stays | `notes/runs/u1u2u5.log` lines 162-200 |
| U6 | MEASURED: 2 reboots per update; stage 78-96 s; the check-and-switch boot takes 141-149 s against 51 s for a plain boot (the spec check alone is 74-78 s); the new system's first boot is 45-50 s. Second system: `j` 2.1G and `k` 8.1G allocated, 98M and 515M used. After the switch, the inactive system holds 0 `schg` files | `notes/runs/u1u2u5.log` lines 12, 33, 38-39, 53, 63, 104, 109, 116, 126; `build/logs/session-20261206T024335Z-u3a-3.console.log` |
| U7 | PASS (messages recorded): other key, refused at stage ("checked against wrong key", rc=1). A tampered file is *accepted* at stage (rc=0) and refused in early boot ("differs from its signed specs"); release 0 stays | `notes/runs/a2u7.log` lines 13-14, 19, 44-49 |
| A2 | PASS: the broken release's first boot finds mode=off, swaps back and reboots ("RELEASE 1 FAILED ITS FIRST BOOT ... SWITCHING BACK"); the next boot is release 0, enforce | `notes/runs/a2u7.log` lines 79-95 |

## Rubric

- **Security:** shown for the decisive case. At securelevel 2, root can write
  the inactive system through a read-write mount and can set `schg` there.
  The flags protect only the running system, and after a switch the inactive
  system holds no flagged files. The early-boot check against the signed
  specs is what stops it: the attacker's kernel and script were refused and
  never ran (U3a 1). Downgrades (U5), wrong keys and tampered files (U7) are
  refused. Still open: U3a (2) and (3) and U3c. The shared gaps from F3 and T0
  remain.
- **Soundness:** updates and rollback work (U1, U2, A2). A power cut during
  `stage` leaves the old system intact, but it blocks all later updates until
  someone runs `fsck` in single-user mode (U4). `stage` should run fsck on, or
  newfs, the inactive partitions itself. The other cut points are untested.
- **Fitness:** 2 reboots and about 1.5 minutes extra boot per update, plus
  1.3-1.6 minutes for stage, and a second full system on disk (10.2G
  allocated). The check boot dominates the cost.
