# R7, option 2 (packaged agents only): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | Host refuses the agents and unsigned code; inside the cell unsigned code runs and world-readable host files are read. |
| Ease of implementation | 3 | About 750 lines of scripts; three rounds of fixes (X set, data limit, test capture). |
| Ease of maintenance | 3 | No OpenBSD patch, but an extra X set, a maintenance-boot install per machine, and two fast-moving ports. |

## How secure the method is
- Held on the host, as root, with counter and log: `codex`, `crush`, their `schg` copies, a Linux program and a changed `/bin/echo` were refused (evidence/tests-run2-20261206T192201Z/session.log lines 77 to 92).
- Installed only from signed packages, no `-D unsigned` (evidence/install-run2-20261203T060023Z/summary.txt).
- From a cell: no signal or sight of host or other-cell processes, no broker socket, no writes to the agents' binaries (session.log lines 118 to 135).
- Got through: a changed, unsigned `/bin/echo` ran in a cell (line 90). Cells check no code.
- Got through: the cell read `/etc/pukara/vexec.manifest`, `/var/log/messages` and another user's world-readable file (lines 104 to 110); the cell adds no read limit over Unix permissions.
- Leaks: writes to `/tmp`, and a line into the host log via `/dev/log` (lines 117, 145).
- These gaps belong to the shared cell, not to this option; the option's own claim (only signed, packaged agents) holds on the host.
- BLOCKED: any real model answer, and an update attempt (no network, no key).

## How easy it was to implement
- Size (trial-metrics): openbsd-patch +0, image +0, tools +169, build +581, docs +401.
- Fault: Codex's dependency dbus needs libX11; the alpha image lacks `xbase80`. The option's (added the X set, a deviation).
- Fault: pkg_add ran out of memory in a maintenance boot; data limit raised in `install-agents.sh`. The harness's.
- Fault: the test script used `head -c`, which OpenBSD lacks; outputs empty and G3a refusals false. The test's; fixed in `1b2541f`.
- What still does not work: nothing in scope; model calls need network and a key.
- One cycle: install about 2 minutes in the guest; test session about 8 minutes (notes/progress.md).

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none in the image; the launcher and installer are prototype scripts.
- Repeated work: a maintenance-boot install on each machine; the X set must be added to the image.
- The install adds a system user (`_dbus`) and files under `/etc`.
- Keys or secrets: none added (OpenBSD's package key is used).
- Breaks without notice: the agents release often and the ports lag (8.0 has Codex 0.157.0, ports later 0.172.0); if a port breaks there is no other route. Crush's FSL licence needs a decision.
- Automated test: yes, `scripts/trials/r7/agent-tests.sh` (trial only, not in the release tests).
