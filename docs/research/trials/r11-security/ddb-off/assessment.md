# R11 security, ddb-off: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Decisive tests passed as root with positive controls; DO-3 not run; reboot after panic not observed |
| Ease of implementation | 5 | 9 lines of configuration and 2 gate lines; worked on the first boot |
| Ease of maintenance | 4 | Own small files only; the check-sysctl gate tests it; no step per release |

## How secure the method is
- DO-0: after boot ddb.panic=0, ddb.console=0 at securelevel 2 (results.md, DO-0).
- DO-1: root at securelevel 2 could not raise either (EPERM, values unchanged).
- DO-4: a forced panic printed `syncing disks...` and no ddb prompt; the
  baseline stopped at `ddb{1}>`. The reboot itself was not observed in this
  run (see the private upstream note).
- DO-5: the new gate passes; the alpha gate flags the change (positive control).
- Not run: DO-3 (serial BREAK).
- Gap not part of the method: `/etc/sysctl.conf` is not on the verification
  list, so root at securelevel 2 can edit it for the next boot.
- Single-user boot gets the debugger back, by design.

## How easy it was to implement
- Size (trial-metrics): openbsd-patch +0 -0; image +11 -1; tools 0; build 0; docs +61.
- Faults on the way, all in the test, none in the option:
  - the borrowed test tool printed grep's exit as the gate's; re-run separately (`ddb-do5`).
  - the panicked guest never powered off; its QEMU was killed by PID.
- What still does not work: nothing in the option.
- One cycle: put session about 1 minute; test boots about 15 minutes, most
  of it waiting for the guest's time limit.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: 9 lines in `/etc/sysctl.conf`, 2 lines in `check-sysctl.sh`.
- Work repeated per release, machine, person or package: none.
- Keys or secrets added: none.
- Could break if OpenBSD renames or drops the ddb sysctls; check-sysctl.sh
  would catch it at boot.
- Automated test: yes, `check-sysctl.sh` (boot gate).
