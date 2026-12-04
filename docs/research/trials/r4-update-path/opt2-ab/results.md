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

## Per test

| Test | Result | Evidence |
|---|---|---|
| F1 | PASS (as predicted): "loader boots sr0j:/bsd" and "root on sd1a"; boot.conf cannot select the root | `build/logs/abdrive-x1-explore-20261203T053536Z.txt`; `notes/progress.md` |
| F2 | PASS: securelevel 0 raw writes rc=0; securelevel 2 EPERM for `j` mounted and unmounted, for newfs and for the label | same |
| F3 | PASS (all outcomes as stated): flagged file EPERM for all four actions; the directory rename works; exec of the planted script refused (refused 0->1); `sh` runs it; listed content runs under another name | same |
| T0 | PASS (as predicted, and a weakness): `vexec.mode=off` written at securelevel 2 persists; boot 3 shows `mode=off hashes=0` | same |
| A1 | PASS: securelevel 2, `mode=enforce hashes=799 refused=0`, `check-immutable.sh` "920, all on the verification list" rc=0 | `build/logs/abdrive-s1-convert-20261203T104002Z.txt` (lines 116-120) |
| U1 | NOT RUN | none |
| U2 | NOT RUN | none |
| U3a | NOT RUN (started, cut off after boot 1; the boot itself shows enforce, refused=0) | `build/logs/u3a.out`, console log above |
| U3b | NOT RUN | none |
| U3c | NOT RUN | none |
| U4 | NOT RUN | none |
| U5 | NOT RUN | none |
| U6 | NOT RUN (no measurements recorded) | none |
| U7 | NOT RUN | none |
| A2 | NOT RUN | none |

## Rubric

- **Security:** not yet shown. The facts the design rests on hold: raw writes
  and label writes get EPERM at securelevel 2 (F2), and vexec refuses unlisted
  code (F3). The tests that would show the early-boot check refusing an
  altered inactive system (U3a, U3c) did not run. Known gaps from F3 and T0
  hold for every option: interpreters are unchecked, directories can be
  renamed at securelevel 2, and `vexec.mode` can be written.
- **Soundness:** the conversion boots into an enforcing, fully flagged system
  (A1). Atomicity under power cuts (U4), rollback refusal (U5) and fallback
  (A2) are untested.
- **Fitness:** unknown. No update was applied (U1/U2), so there are no figures
  for reboots, boot time, disk or maintainer steps (U6).
