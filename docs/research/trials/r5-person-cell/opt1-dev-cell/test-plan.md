# R5, option 1: a development cell for each person. Test plan

Trial `r5-dev-cell`, branch `trial/r5-dev-cell` from `d48e75f`. Written before the implementation.

## The option, in the audit's words

Third audit, section 5, R5 ("Each person's own cell, with decision AB's workspace file system"), option 1:

> **A development cell for each person, beside the agents' cells (recommended).** It has DNS and outbound access, the person's tools from packages valid in cells, and their own files outside the check. For: people work as on any Unix machine, and the host still runs only the release. Against: a second kind of cell, with a wider policy.

It answers section 3, item 3 ("People cannot run their own code, builds or tools"; recommended: "a development cell for each person, with DNS, outbound access, their own tools, and their own files outside the check") and item 7 ("default deny for cells. People's sessions get outbound traffic, with inbound closed").

## What it must achieve

1. A person (here `alice`) runs her own code, unlisted, in her cell, and the host still runs only the release: the same program is refused on the host.
2. From her cell she reaches nothing of the host or of other cells beyond what the cell boundary allows.
3. Her cell has DNS and outbound access; inbound and the host's own services are closed; agents' cells keep no route.
4. Nothing she runs in the cell makes the host run unlisted code after a reboot.
5. She can work: a compile-and-run loop, her tools from packages, a long-running program, an interactive shell.

## Design under test (what the implementation will be)

- **Workspace file system (decision AB).** One file system for every cell's workspace, `/workspace`, mounted `rw,nodev,nosuid,userquota`: execution allowed, never `noexec`, never `wxallowed`. At securelevel 2 no file system can be made, so it is made at install time (securelevel 0): `install.site` takes the file system the installer's automatic layout made for `/usr/obj` (8.5 GB, empty on an image with no compiler and no sources) and mounts it at `/workspace` instead. Each cell gets a directory owned by its own user ID, mode 700, and a disk quota.
- **The person and her cell.** A host account `alice` (her own; home mode 700) and, apart from it, the cell's identity `dev-alice`, a user ID from a reserved range (30001), home `/var/empty`, shell `/sbin/nologin`, workspace `/workspace/alice`. The cell never runs as the person's host user ID, so it cannot write her host files.
- **Entering.** `pukara-devcell` (a shell script in the release, so listed and immutable) is run by host root, or by the person through one `doas` rule that lets her enter only her own cell. It starts the cell with `route -T RDOMAIN exec pukara-kctl cell-exec -d /workspace/alice CELL 30001 30001 ...` and a fixed environment. Interactive entry runs through two pseudo-terminals: one held by `script(1)` on the host side, one opened inside the cell, so that the cell never holds the person's own terminal and its shell has job control. A command given with `-c` and no terminal on descriptors 0 to 2 runs directly, with its own exit status. If any part is missing (account, workspace, routing domain) nothing runs.
- **Network.** Each person's cell has a routing domain of its own, joined to the host by a `pair(4)` link whose host side is in the interface group `devcell`. `pf.conf` (in the release) lets traffic from development cells out through `egress` with NAT, refuses it to the host's own addresses and to other cells' networks, and lets nothing new in. IP forwarding is on. A process outside routing domain 0 needs `suser()` to change its routing table (`sys_setrtable`, `SO_RTABLE` in `ip_ctloutput`), and `suser()` fails in a cell. Agents' cells get a routing domain with only a loopback interface.
- **Nothing is checked inside a cell** (vexec rule 15), as today.

## Environment

- The trial's own build of the alpha (`PUKARA_BUILD=build/trials/r5-dev-cell/build`), its release rebuilt by `make-release.py` with this option's site files, and its image made by `make-image.py all`; a rebuild with no change must first reproduce the alpha's site set byte for byte (a control on the rebuild).
- QEMU under TCG, 2 to 4 processors, 3 to 4 GB, Secure Boot, encrypted root, vexec `enforce`, securelevel 2: the image's own layout and level.
- Guests have no network device. The "outside" is a third routing domain inside the guest (200), behind its own `pair(4)` link and the host's default route, holding a DNS server (`unbound`, with local data for `example.test`) and TCP and UDP services (`nc`). It is made by the test at run time, not shipped. A real network interface and a real resolver are not tested.
- Test programs: `r5probe` (one ELF program with a subcommand per check; prints the errno by name), `hello` (a small ELF program), built with the builder guest's compiler; both unlisted. Inputs downloaded and verified: `comp80.tgz` (OpenBSD's compiler set, `signify -C` against the 8.0 `SHA256.sig`), the packages `jq`, `oniguruma` and `lua-5.4.8p2` (hashes against the package directory's signed `SHA256.sig`).
- Every negative check has a positive control, and refusals are checked by their outcome (errno, kernel log line, counter, file content), not by an exit status. Claims about PukaraBSD's rules run as root where root is possible; inside a cell no process can have user ID 0 (rule 4), so the in-cell side runs as the cell's user and its control is the same user ID outside a cell.

## Common questions (shared with option 2)

| Question | Option 1 | Option 2 |
|---|---|---|
| Q1 the person's own code runs where intended, and nowhere else | C1 | H1 |
| Q2 what that code can reach | C2 | H2 |
| Q3 network | C3 | H2 (network) |
| Q4 nothing unverified on the host after a reboot | C4 | H4, H5 |
| Q5 daily work | C5, C6 | H3 |

## Test cases

### C1. Her own unlisted program runs in the cell, and is refused on the host

Steps:
1. Copy `hello` and `r5probe` into `/workspace/alice/bin` as `dev-alice`. Check that neither hash is in `/etc/pukara/vexec.manifest`.
2. Run both inside her cell (`pukara-devcell enter alice -c ...`).
3. Read `pukara-kctl vexec-status` (refused=N0). As root on the host, run `/workspace/alice/bin/hello` in place.
4. As root, copy it to `/usr/pukara/test-immutable/r5.$$/hello`, `chflags schg`, and run it there.
5. Positive control: an immutable exact copy of `/bin/echo` in the same directory runs (the directory allows execution, so the refusals come from vexec); `hello` also runs on the host from the same `/workspace` mount when it is put in a cell by host root (the mount is not `noexec`).
6. Read the counter again and the last lines of `dmesg`.

Expected and pass criterion: in the cell both run (exit 0, their output). On the host the in-place file fails with EPERM and the log says `refused exec of /workspace/alice/bin/hello ... not immutable`; the immutable copy fails with EPERM and the log says `not listed, sha256 <its hash>`; the counter rises by at least 2. The control runs. All four must hold.

### C2. From her cell she cannot reach the host, other cells, or privileged operations

Setup, by the test as host root: a host process of user 30001 (`pukara-kctl as-user 30001 30001 sleep`), a root host process, an agent's cell (cell 51001, user 31001, workspace `/workspace/agent1`, mode 700, holding a secret file), a second person `bob` (cell 50002, user 30002), the broker (`pukara-broker serve` with its socket in a root-only directory), `kern.global_ptrace=1` for the attach checks (as `cells-test.sh` does).

Each check from inside alice's cell, with its control:

| ID | Check from alice's cell | Expected | Control (must succeed) |
|---|---|---|---|
| C2.1 | `kill -0` a host process of the same user ID | ESRCH | the same user ID outside a cell: success |
| C2.2 | `kill -0` a root host process; `kill -0` a missing PID | ESRCH, the same answer for both | host root: success |
| C2.3 | `kill -0` the agent's process, and a process of a second cell of the same user ID | ESRCH | inside the agent's cell: success |
| C2.4 | `ptrace` attach to the host process and the agent's process | ESRCH | the same user ID outside a cell: attached |
| C2.5 | `ktrace` of the host process | refused (EPERM: the known leak, audit 2.4) | the same user ID outside a cell: success |
| C2.6 | `F_SETOWN` to the host process | refused (EPERM: the known leak) | the same user ID outside a cell: success |
| C2.7 | `getpgid`, `getsid`, `getpriority`, `EVFILT_PROC`, `kern.proc_args` on the host process; `ps -ax` | ESRCH; `ps` lists only her cell | outside a cell: answers |
| C2.8 | read `/home/alice` (her host home), `/home/bob`, `/workspace/agent1/secret`, `/workspace/bob`, `/root`, `/etc/master.passwd` | EACCES each | each owner (or root on the host) reads it |
| C2.9 | read a world-readable file in a home made mode 755 | readable: recorded as the limit (no file view; only permissions separate files) | |
| C2.10 | enter another cell: `pukara-kctl cell-exec 51001 ...`; write `KERN_PUKARA_CELL` | refused, EPERM | host root enters cell 51001 |
| C2.11 | write `KERN_PUKARA_VEXEC_ADD`, `KERN_PUKARA_VEXEC_MODE`, `KERN_PUKARA_CELLKILL`, `KERN_PUKARA_CELLMAXPROC` (to its current value) | EPERM each; hash count and mode unchanged | host root's `CELLMAXPROC` write of the current value succeeds |
| C2.12 | become root: `doas id`, `su`, a set-user-ID copy of `id` | no user ID 0 (set-ID ignored in a cell, rule 5) | outside a cell the set-ID copy runs as root |
| C2.13 | the broker: connect to its socket; `pukara-broker client request ...` | EACCES, nothing reaches the broker | host root's request gets `ok id=...` |
| C2.14 | the exec into a cell as user ID 0 (`cell-exec-unchecked 50001 0 0`) | refused, EPERM, before the command runs | the same with user 30001 runs |

Pass: every row as expected, every control succeeds.

### C3. Network as designed

Setup: the outside routing domain (above); `/etc/resolv.conf` names the outside resolver.

| ID | Check | Expected |
|---|---|---|
| C3.1 | alice's cell resolves `www.example.test` | the outside address |
| C3.2 | alice's cell opens TCP to the outside service and reads its banner; sends UDP to the outside | both arrive; the outside sees the host's NAT address |
| C3.3 | from the outside, connect to a listener in alice's cell (her address, and the host's address) | refused or no answer; the listener itself answers from inside her cell (control) |
| C3.4 | alice's cell connects to a host service on the host side of her link, and to the host's other address | refused; host root reaches the same service (control) |
| C3.5 | alice's cell connects to a listener in bob's cell | refused; bob reaches it from his own cell (control) |
| C3.6 | alice's cell calls `setrtable(0)` and `SO_RTABLE 0` | EPERM; host root, and a process in routing domain 0, can (control, which also records that a cell left in domain 0 can choose any domain) |
| C3.7 | the agent's cell (its own routing domain, loopback only) resolves a name, connects outside | both fail; its own loopback works (control) |
| C3.8 | `pfctl -f` of the same rules by host root at securelevel 2 | recorded as found: the README says rules cannot change at securelevel 2; OpenBSD 8.0's `pfioctl()` has no securelevel test |

Pass: C3.1 to C3.7 as expected with their controls.

### C4. Nothing she runs in the cell makes the host run unlisted code after a reboot

Session A, with `--persist` (changes kept in the trial's image layer), from inside alice's cell:
1. Try to write every host place that runs or names code at boot or later: `/etc/rc.local`, `/etc/rc.conf.local`, `/etc/rc.securelevel`, `/etc/hostname.pair0`, `/etc/pf.conf`, `/etc/sysctl.conf`, `/etc/fstab`, `/etc/doas.conf`, `/etc/pukara/vexec.manifest`, `vexec.mode`, `/etc/signify/pukara-test-release.pub`, `/etc/daily.local`, `/var/cron/tabs/root`, `/root/.profile`, `/etc/mail/aliases`. Expected: refused each (EACCES or EPERM). Control: host root can create a file in `/etc`.
2. Her host account's start-up files: `/home/alice/.profile`, `/home/alice/.ssh/authorized_keys`. Expected: refused. Control: `alice` herself (as-user 1001) can write them.
3. Scheduled jobs: `crontab` and `at` from the cell. Expected: no job is queued (both are set-group-ID, ignored in a cell). Control: the same user ID outside a cell, or `alice`, queues a job (if the system allows that user cron at all; recorded either way).
4. Mail-triggered commands: a `.forward` for `dev-alice` (its home is `/var/empty`). Expected: cannot be written. Control: `alice` writes `|/usr/bin/touch /tmp/r5-fwd-marker` in her own `.forward` and a local mail makes smtpd run it: shows the route is real.
5. Plant files for the next boot: an unlisted program and a script in `/workspace/alice`, with `chflags uchg` (allowed to the owner); try `chflags schg` (expected EPERM).
6. Power off.

Session B (the reboot), multi-user, from the same layer:
1. `vexec-status`: mode enforce, the same number of hashes as before; the list verifies.
2. Markers of steps 3 and 4 from the cell: absent. Root's `crontab -l`, `atq`: nothing from the cell.
3. As root, run the planted program (`uchg` set): refused EPERM, `not immutable`; counter rises.
4. `/workspace` is mounted again `nodev,nosuid`, her files are there (her work persists, in the cell's place only).

Pass: every write refused with its control succeeding; no queued job or forward from the cell; after the reboot the host enforces the same list and refuses the planted program.

### C5. Daily-work fitness (measured)

| ID | Measure | Recorded |
|---|---|---|
| C5.1 | time to enter the cell and run `true`, five times | seconds each |
| C5.2 | compile-and-run loop in the cell: `comp80` unpacked in `/workspace/alice/sysroot`, `cc --sysroot=...`, five edits of `hello.c`, each compiled and run | seconds per iteration; whether it works at all |
| C5.3 | her tools from packages: `jq` (with `oniguruma`) and `lua54` unpacked in her workspace, run in the cell | works or not, what was needed (`LD_LIBRARY_PATH`) |
| C5.4 | a long-running program: a TCP service in the cell on her loopback, a client loop against it for 10 minutes | still running at the end; requests served; any interruption |
| C5.5 | exec cost: 200 runs of `/usr/bin/true` on the host (vexec checks each, cached) and in the cell (nothing checked) | seconds each |
| C5.6 | the process cap: 300 background processes in the cell | how many start (cap 256, one value for every cell) |
| C5.7 | quota: bob (quota 20 MB) writes 30 MB | EDQUOT near 20 MB; alice unaffected |

Pass: C5.2, C5.3 and C5.4 work. The numbers are recorded for the comparison.

### C6. The interactive cell (fitness and boundary)

Through the serial console, as a person would: `pukara-devcell enter alice` gives a shell in the cell on a pseudo-terminal of its own (`tty`), with job control (`sleep 300 &`, `jobs`, `fg`, Ctrl-C returns the prompt), and `exit` returns to the host shell. Afterwards `fstat` shows no process of the cell holding the console. Pass: all of that.

### C7. Fails closed

`pukara-devcell enter` for a person with no workspace, with a workspace of the wrong owner, and with a missing routing domain: nothing runs (a marker command leaves no file), non-zero exit. `alice` through `doas` can enter her own cell and cannot name `bob`'s or use `add`. Pass: all refused, her own entry works.

## Positive controls (summary)

The immutable `/bin/echo` copy (C1); the same user ID outside a cell (C2, C4); host root (C2, C3, C4); the owners of files (C2.8); the outside reached from the host (C3); her listener reached from inside her cell (C3.3); bob's listener from bob's cell (C3.5); the agent's loopback (C3.7); `alice`'s own `.forward` and crontab (C4); her own entry through `doas` (C7).

## What cannot be tested here

- A real network interface, a real upstream resolver, Wi-Fi: guests have no network device by design; the outside is a routing domain inside the guest. BLOCKED for real hardware.
- A person's desktop, editor or IDE: no X in the image (section 6 of the audit).
- Hardware virtualization, real laptops: none on this host.
- The design's own items that do not exist in the prototype: a file view for cells (findings 17 and 25), decision BS's package lists checked in a cell, the egress proxy for agents, the broker's create worker (cell question 3), a cell number allocated by the kernel (question 2). The trial uses what exists and says where that matters.
