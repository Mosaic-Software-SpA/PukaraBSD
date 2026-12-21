# Trial r11k-privileged-groups: test plan

Written before the implementation. Track `r11k-`, branch `trial/r11k-privileged-groups`, made from `d48e75f`. The alternative is the alpha as it is, which is also the baseline of every test.

## The option, in the audit's words
Third audit, section 2.4: "The kernel refuses group 0 at cell entry, but other privileged groups, such as `kmem`, `operator` and `auth`, can enter a cell (patch 0101, lines 493 to 508). On OpenBSD `wheel` is group 0, so it is refused." R11: "complete the cell-boundary inventory, and refuse privileged groups other than 0."

## What it must achieve
No process in a cell holds a group that carries authority on OpenBSD, as its real, effective or saved group ID or as a supplementary group. The kernel itself refuses the exec that would put such a process in a cell, whatever launched it, with `EPERM`, and leaves a log line that names the group. Ordinary users still enter.

## The rule, and why
Three candidates were named in the brief. What the groups can do was read from OpenBSD 8.0's own files: `etc/group` (90 groups), every file and directory of `base80.tgz` and its nested `etc.tgz` whose group bits grant more than the "other" bits, every set-group-ID file, the device nodes `dev/MAKEDEV` makes, and `/etc/rc` (scan: `notes/groupscan.py`, git-ignored). In a cell set-ID bits are ignored (rule 5), so a group whose only power is "may run a set-ID program" (`_shutdown`, `network`) loses it there; groups that open files and devices directly keep it:

| Group (gid) | What membership opens, in base 8.0 |
|---|---|
| `operator` (5) | read every disk, raw and block (`/dev/rsd*`, `/dev/sd*`, mode 640), the decrypted softraid volume included; tapes and changers (660); writes `/etc/motd` and `/etc/dumpdates` (664) |
| `kmem` (2) | `/dev/ksyms` (640, the running kernel's symbols), `/dev/nvram` (440); `/dev/mem` and `/dev/kmem` (640) are also refused by the kernel above securelevel 0 |
| `tty` (4) | write to every logged-in user's terminal (`login` and `sshd` give it mode 620, group `tty`) |
| `_shadow` (65) | read `/etc/spwd.db`, every password hash (640) |
| `utmp` (45) | rewrite the login records: `/etc/rc` makes `/var/run/utmp` mode 664, group `utmp`, at every boot |
| `auth` (11) | the BSD authentication helpers' directory, `/var/db/yubikey` (770) |
| `crontab` (66) | `/var/cron/tabs` (1730), `/var/cron/atjobs` (1770), `cron.deny`, `at.deny` (660) |
| `dialer` (117) | the serial lines, `/dev/cua*`, `/dev/tty0*` (660) |
| `_sndiop` (110) | the audio devices, recording included (660) |
| `daemon` (1), `_unbound` (53), `_nsd` (97), `_smtpq` (103), `authpf` (72), `games` (13) | write their spool, trust-anchor, zone, queue and state directories |
| the 67 `_` groups, most of them daemons' | their daemons' run-time sockets and state, made at run time |

- **(a) A fixed list** (`operator`, `kmem`, `tty`, `_shadow`, ...). Precise today; it fails open: a group OpenBSD or a package adds later, or one that only owns run-time files, passes until someone adds it.
- **(b) Every group below a number.** OpenBSD's 88 groups other than `nogroup` and `nobody` are numbered 0 to 121; `adduser(8)` starts ordinary users at 1000 (`uid_start = 1000`). A rule by number fails closed: any new system group below 1000 is refused without a change. It refuses some harmless groups too (`users`, `guest`), which a cell never needs. It lets through `nogroup` (32766) and `nobody` (32767), which own nothing in base.
- **(c) Every group that owns a device node or a privileged file in base**, computed from the release. It misses what is made at run time (`utmp` from `/etc/rc`, `tty` on login terminals, the daemons' sockets), so it is (a) generated, and it needs a list carried to the kernel, with its own failure path.

Chosen for the trial: **(b), every group ID below 1000** (`PUKARA_CELL_MINGID` in `sys/pukara.h`). It is the only one of the three that is right for groups nobody has looked at, and it is three comparisons in the kernel. User IDs are out of scope (the brief names groups); the same reasoning applies to them, and the results will say so.

## Environment
- The trial's copy-on-write layer over the alpha image (`pukara.qcow2`): encrypted root, Secure Boot, securelevel 2, `rc.securelevel` has loaded the signed list and set vexec to `enforce`.
- Baseline: that image as it is, with the alpha kernel.
- Trial: the kernel built from this branch (`kbuild scripts/alpha/build-kernel.sh --prototype`, incremental on the trial's own builder layer), copied over `/bsd` in a single-user boot with `--persist`. Nothing else in the image changes: `pukara-kctl` is the image's own (listed, immutable); only patch 0101 changes.
- The tests run as root in a normal multi-user boot (`pkrsession.py`, throwaway layer), at securelevel 2 with vexec in `enforce`. The new `cells-test.sh` reaches the guest on the input disk and runs as `sh cells-test.sh`: a listed shell reading a file, which vexec does not check (its known limit 5), so the test needs no list entry.
- Each run drops from root to the user with `pukara-kctl cell-exec-unchecked` (for tests only), which sets exactly the IDs given and checks nothing, so a refusal can only come from the kernel. Cell numbers are new for each run, as in the alpha's tests.

## Test cases
Unless said otherwise, "refused" means: the command did not run (its marker is absent), the launcher exited 126 with `pukara-kctl: exec /bin/sh: Operation not permitted` (the `execve` failed with `EPERM`), and nothing else failed first.

| ID | Steps | Expected on the trial kernel | Pass when |
|---|---|---|---|
| PG-0 | `uname -v` style version line, `sysctl kern.securelevel`, `pukara-kctl vexec-status`, the test's own cell | `+prototype` kernel, securelevel 2, `mode=enforce`, cell 0 | all four as expected |
| PG-1 (control) | user and group 20007, no other group, enter cell A and print cell and IDs | enters | the probe prints `cell=A uid=20007 gid=20007 groups=20007` |
| PG-2 (control) | gid 1000, supplementary 1000 and 20007 | enters | the probe runs, with those IDs |
| PG-3 | every group of the image's `/etc/group` numbered 1 to 999 (87 in OpenBSD's file) as the primary group (real, effective and saved) | each refused | all refused |
| PG-4 | every such group as a supplementary group, beside 20007 | each refused | all refused |
| PG-5 | gid 999, which `/etc/group` does not name, primary and supplementary | refused | both refused (the rule is by number, not by name) |
| PG-6 (control) | the groups of `/etc/group` at or above 1000 (`nogroup`, `nobody`), primary and supplementary | enter | the probe runs |
| PG-7 | the kernel's log: one refusal of `operator` as primary group, one of `kmem` as supplementary group, after a quiet second each | `cell: refused exec into cell A by pukara-kctl[PID] uid 20007: group 5 is below 1000`, and `...: supplementary group 2 is below 1000` | both lines in `dmesg` |
| PG-8 | the ordinary launcher, `pukara-kctl cell-exec A 20007 5 ...`, which refuses only ID 0 itself | refused by the kernel | refused, as defined above |
| PG-9 (attack) | in a cell, with one group each: `operator` reads 1 MiB of the root volume's raw device; `kmem` reads `/dev/ksyms`; `_shadow` reads `/etc/spwd.db`; `tty` tests write access to root's login terminal; `utmp` tests write access to `/var/run/utmp` | each refused at entry | all five refused |
| PG-9c (control) | the same five commands in a cell as user 20007 without the group | each fails for lack of permission | none succeeds, on either kernel |
| PG-10 | user ID 0, group 0 and supplementary group 0 (the alpha's three checks) | refused, and now logged (`user ID 0`, `group 0 is below 1000`, `supplementary group 0 is below 1000`) | refused and the three lines in `dmesg` |
| PG-11 | 40 refusals started at once into a cell of their own, then one more after a quiet second | at most 10 lines a second; the rest counted in `cell: N lines not logged` | lines + N = 40, and lines at most 10 per started second |
| PG-12 (regression) | the image's own `cells-test.sh` and `vexec-test.sh` (`/usr/pukara/share/tests`) | pass as on the alpha | both print "all checks passed" |

On the baseline, PG-3, 4, 5, 7, 8, 9, 10's log part and 11 are expected to fail (the gap, shown), and the controls to pass. A trial result counts only if its control passed in the same run.

## What cannot be tested here
- A process whose real or saved group alone is privileged: no tool in the image sets the three group IDs apart (`cell-exec-unchecked` sets them equal), and the image has no compiler; an unlisted helper cannot run in the host under `enforce`. The code compares each of the three the same way; this stays NOT RUN.
- An exec by a process already in a cell that holds a privileged group: the entry rule and `suser()` failing in a cell leave no way to reach that state, so the "in a cell" branch of the log line cannot be shown.
- Audio and serial-line access (`_sndiop`, `dialer`): the guest has no audio device, and its serial line is the console the harness drives.
- The full boot test (`boot-test.py`): its `kernel-identity` step compares `/bsd` with the release's kernel, which this trial does not rebuild.
