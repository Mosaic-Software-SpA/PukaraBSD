# Trial r11k-privileged-groups: results

Branch `trial/r11k-privileged-groups`: test plan `325f825`, implementation `5d716fe` (patch 0101 and `prototype/kernel-tools/cells-test.sh`), both from `d48e75f`. The alternative is the alpha as it is.

## Verdict
**Adopt.** The kernel now refuses, at exec into a cell, every group ID below 1000: effective, real and saved group, and every supplementary group, as well as user ID 0 (as before). It logs each refusal and limits the log to 10 lines a second. On the alpha a process entered a cell with any of the 87 privileged groups of `/etc/group` and used them: it read the root volume's raw device, the kernel's symbols and the password hashes, and could rewrite the login records. On the trial kernel none of them enters, the refusal is the kernel's (`EPERM` from `execve` and a kernel log line naming the group), and ordinary users and groups from 1000 up still enter.

## The rule, and why
Every group below 1000, not a fixed list and not "groups that own a device or file in base" (test plan, section "The rule"). OpenBSD gives system groups numbers below 1000 and users numbers from 1000 (`adduser`'s first ID), and packages add their `_` groups below 1000 too. A fixed list or a scan of base ownership misses groups added later (packages, the operator's own) and grants nothing a user group needs. Above 1000 only `nogroup` (32766) and `nobody` (32767) exist in base; both own nothing. The rule fails closed: a new system group is refused without a change to the kernel. Its limit: a group from 1000 up that an administrator gives powers to is not caught; the constant `PUKARA_CELL_MINGID` in `pukara.h` says so.

## Environment and evidence
The trial's copy-on-write layer over the alpha image (encrypted root, Secure Boot, securelevel 2, vexec in `enforce`, 798 hashes). Baseline on the alpha kernel (`/bsd` sha256 `5b1a5000…`); trial on this branch's kernel (`2b09781b45a83b0a841fb7a9ac5b89f1706c51604b65f2be93e8ba1a9e33ea0e`, built with `scripts/alpha/build-kernel.sh --prototype` in 193 s, no warnings), copied over `/bsd` in a single-user boot (the brief's shortcut, not a rebuilt release and image). The test is the branch's `cells-test.sh`, run as root in a normal boot; the image's own `cells-test.sh` and `vexec-test.sh` follow it.

Logs, under `build/trials/r11k-privileged-groups/build/logs/`:
- baseline: `session-pg-baseline-20261203T034228Z.out` (103 ok, 15 FAIL)
- kernel install: `session-pg-install-20261203T053336Z.out` (hash before `5b1a5000…`, after `2b09781b…`; the alpha kernel kept as `/bsd.alpha`)
- trial: `session-pg-trial-20261203T053848Z.out` (119 ok, 0 FAIL; the version line reads "PukaraBSD 0.0-alpha+prototype", `kern.securelevel=2`, `mode=enforce hashes=798`)

## Results
| ID | Baseline (alpha) | Trial | Result |
|---|---|---|---|
| PG-0 | securelevel 2, enforce, test outside every cell | the same, new kernel's hash | PASS |
| PG-1 (control) | a command in cell 68688 reports its cell; its child inherits it | the same | PASS |
| PG-2 (control) | gid 1000 with 1000 and 20007 enters | "group 1000, with supplementary groups 1000 and 20007, enters cell 68688" | PASS |
| PG-3 | all 87 groups from 1 to 999 "ran" as the group | "the kernel refuses each of the 87 groups of /etc/group from 1 to 999 as the group" | PASS |
| PG-4 | all 87 "ran" as a supplementary group | "the kernel refuses each of them as a supplementary group" | PASS |
| PG-5 | group 999 ran, both ways | refused both ways; logged "group 999 is below 1000" and "supplementary group 999 is below 1000" | PASS |
| PG-6 (control) | `nogroup`, `nobody` enter | the same | PASS |
| PG-7 | no log line | "refused exec into cell 68690 by pukara-kctl[97463] uid 20007: group 5 is below 1000", and the supplementary group 2 line | PASS |
| PG-8 | the ordinary launcher ran "cell=44586 uid=20007 gid=5 groups=5" (the tool checks no group) | "the kernel refuses group 5 to the ordinary launcher too" | PASS |
| PG-9 (attack) | group 5 read 1 MiB of `/dev/rsd3c`; group 2 read `/dev/ksyms`; group 65 read `/etc/spwd.db`; group 45 could write `/var/run/utmp`; group 4: not shown (below) | "nothing enters a cell" with each of the five groups | PASS |
| PG-9c (control) | without the group, each of the five commands fails | the same | PASS |
| PG-10 | user ID 0, group 0, supplementary group 0 refused, but not logged | refused and logged ("uid 0: user ID 0", "group 0 is below 1000", "supplementary group 0 is below 1000") | PASS |
| PG-11 | 41 refusals: nothing logged | "41 refusals in 2 s: 11 lines logged, 30 counted as not logged" (the count comes as "cell: 30 lines not logged") | PASS |
| PG-12 (regression) | image's tests pass | "cells: all checks passed", "vexec: all checks passed" | PASS |

The refusal comes from the kernel: `pukara-kctl` refuses only user ID 0 itself (PG-8 on the alpha shows it starts group 5), and every refusal in the trial is the `execve` error "Operation not permitted" (exit 126) with a kernel line naming the ID that was refused.

## Not shown, not run
- **Group 4 (`tty`) power**: not shown on the alpha, because root's terminal `/dev/tty00` is mode 600 on this image (`crw------- root tty`); the group's power over other users' terminals stays. Entry with group 4 is refused on the trial kernel (PG-3, PG-9). PASS for the refusal; the power itself NOT RUN.
- **A real or saved group that differs from the effective one**: no base tool sets them apart before an exec; the kernel checks all three (code). NOT RUN.
- **Gaining a privileged group inside a cell**: cannot happen there (set-ID bits are ignored and `setgroups` needs root, which a cell refuses); not tested again. NOT RUN.
- **Audio and serial device groups** (`_sndio`, `dialer`): no such device in the guest. NOT RUN; they are refused like every other group below 1000 (PG-3).
- **Cost**: not measured. The check is at most 3 + 16 comparisons at an exec into a cell, against the hash of every program. NOT RUN.
- **A rebuilt release and image** (the faithful route): not done; the kernel was copied over `/bsd`. NOT RUN.

## Rubric
- **Security**: closes the hole the audit names. With the alpha, root dropping a user into a cell kept that user's groups, and through them raw disk, kernel memory symbols, password hashes and login records; the prototype claimed "nothing privileged in a cell" but checked only ID 0. A fail-closed rule by number covers groups that do not exist yet. Remaining: a group from 1000 up given powers by an administrator.
- **Soundness**: the check sits where the alpha's ID-0 check was (`cell_exec_allowed()`, after `single_thread_set()` in `execve`), on the credentials the program will run with, so no launcher can skip it. The log is rate limited (`ppsratecheck`, 10 a second, then a count of the lines not logged), so refusals cannot flood the console.
- **Fitness**: about 60 lines of kernel code and one constant; no new interface; the tool is unchanged. A launcher that passes system groups into a cell now gets `EPERM` and a log line saying which group. Adopting it changes rule 4 of `docs/specs/cell-interface.md` ("No process in a cell has user or group ID 0"), which must then name every group below 1000 and the log line; the specification is not changed in this trial (read only).

## Rollback
The next trial (`r11k-vexec-cache`) is a new `mktrial` from `d48e75f`, with the alpha kernel in its image; nothing of this branch is in it.
