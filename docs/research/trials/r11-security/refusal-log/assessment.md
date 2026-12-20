# R11 security, refusal-log: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 2 | Root cannot erase a logged refusal, but editing syslog.conf stops later ones reaching the file |
| Ease of implementation | 4 | 24 lines of userland; worked on its first run; rotation left out |
| Ease of maintenance | 3 | Small own files, but the file grows and needs manual pruning on each machine |

## How secure the method is
- Held, as root at securelevel 2: truncate, dd truncate, dd overwrite, mv, rm, chflags nosappnd were all
  refused, and the earlier line stayed (`build/trials/r11-refusal-log/build/logs/session-rl-test3-20261206T192457Z.out` lines 15 to 33). Control: the same truncate works on
  /var/log/messages (line 35).
- Held: six forced newsyslog rotations leave the line (line 40); the baseline loses it.
- Held: stopping syslogd only delays the line; the kernel buffer delivers it on restart (line 63).
- Got through: editing /etc/syslog.conf and reloading syslogd; the next refusal is not in the file (line 54).
  The fix is a change to the implementation (schg on syslog.conf), so the rating is 2.
- Gap shared with the baseline: in a 300-run burst only 229 refusals are accounted for (lines 43 to 45);
  the kernel's rate limit reports dropped lines late. Not a fault of this method.
- Not run: RL-5 (rotation, not implemented); kernel message buffer overrun.

## How easy it was to implement
- Size (trial-metrics): openbsd-patch +0, image +24, tools +0, build +0, docs +91.
- Faults, all the test's, none the option's: the session runs scripts with -e; test-work missing on a
  fresh boot; a failed redirection on `:` ends sh. Three runs of the test (notes/progress.md).
- Still missing: rotation or pruning of /var/log/kernel; the derived syslog.conf edit in make-release.py.
- One apply-and-test cycle: about 4 minutes (two guest boots).

## How easy it is to maintain
- Patch to OpenBSD's own files: none. It appends one line to /etc/syslog.conf at install.
- Own code that ships: 24 lines in install.site and rc.securelevel.
- Repeated work: pruning the file in single-user mode on each machine as it grows (about 114 bytes per
  logged refusal).
- Keys or secrets added: none.
- Breaks without notice if syslogd stops opening files with O_APPEND, or rc.securelevel moves in /etc/rc;
  no automated test would catch it today.
- Automated test: no (the trial's script notes/rl/test.sh is not in the boot test).
