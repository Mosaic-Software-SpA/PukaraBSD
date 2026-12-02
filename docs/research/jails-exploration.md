# BSD jails as an isolation layer for agents

Explored 2026-11-30. Sources read:
[`freebsd/freebsd-src` at `a9067a537f`](https://github.com/freebsd/freebsd-src/tree/a9067a537fb2f664ac96d33bcb1b6d424a7116ed)
(a sparse checkout of `sys/kern`, `sys/sys`, `sys/net*`, `sys/vm`, `sys/ufs`,
`sys/fs`, `sys/security`, `sys/compat/linux`, `usr.sbin/jail`), the security
advisories in
[`freebsd/freebsd-doc` at `5b83d0344d`](https://github.com/freebsd/freebsd-doc/tree/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories),
and the local `openbsd-src/` and `netbsd-src/` clones. Hook counts below cover
only the checked-out FreeBSD directories, so they are lower bounds.

**Outcome (2026-11-30):** option 1 below was chosen and the jail port was dropped ([plan 26, decision S](../plans/26-ai-agent-safeguards.md)). The rest of this document is the evidence as explored.

## Neither of our source trees has jails

OpenBSD's kernel has no jail code. NetBSD's has none either (one unrelated
string match in `sys/kern`, `sys/sys` and `sys/secmodel`). Jails are a FreeBSD
feature (DragonFly inherited them), so using them means porting.

## What a FreeBSD jail is

A kernel object (`struct prison`) attached to a process's credentials. It is
inherited across fork and exec and cannot be left. That is the property
PukaraBSD wants for a cell. OpenBSD has no such object: `pledge` and `unveil`
restrict a process, and an `unveil` list is kept across exec only when
execpromises are set (corrected on 2026-12-01: this note first said that
OpenBSD clears `unveil` on exec; see
[plan 26](../plans/26-ai-agent-safeguards.md)). Keyed on that object, the
kernel enforces:

- a filesystem root the process cannot leave;
- a process view limited to the same jail (visibility, signals, debugging);
- a reduced root: the jail privilege check lists 144 of FreeBSD's 249 named
  privileges and denies everything else
  ([`kern_jail.c`](https://github.com/freebsd/freebsd-src/blob/a9067a537fb2f664ac96d33bcb1b6d424a7116ed/sys/kern/kern_jail.c),
  `prison_priv_check`), with 23 `PR_ALLOW_*` switches to grant more;
- its own IP addresses, or a whole virtual network stack (`vnet`);
- nesting: a jail can create child jails only up to `children.max`, which is
  zero by default, and a child's securelevel is never lower than its parent's
  ([`jail.8`](https://github.com/freebsd/freebsd-src/blob/a9067a537fb2f664ac96d33bcb1b6d424a7116ed/usr.sbin/jail/jail.8));
- resource accounting per jail and per ancestor jail through `rctl`
  ([isolation survey, section 5.2](agent-isolation-survey.md)).

## Cost of the FreeBSD implementation

| Piece | Size |
|---|---|
| `sys/kern/kern_jail.c` | 5,803 lines |
| `sys/sys/jail.h` | 628 lines |
| `usr.sbin/jail` (tool and config parser) | about 3,800 lines |
| `rctl` and its accounting (`kern_rctl.c`, `kern_racct.c`) | 3,491 lines |
| `cr_prison` references | 216 lines in 49 files |
| `priv_check` call sites the jail check depends on | 377 lines in 123 files |
| IP-address checks (`prison_check_ip*` and similar) | 140 lines in 28 files |
| `vnet` macros | 1,120 lines in 133 files |
| Tunable parameters in `jail.8` | 91 |

Two dependencies matter for a port to an OpenBSD-derived kernel:

- **The privilege framework.** Jailed root works because every privileged
  operation in FreeBSD names one of 249 privileges. OpenBSD has a single
  `suser()` check, at 264 call sites in 103 files (excluding the graphics
  drivers). Supporting root inside a jail means classifying each one.
- **`vnet`.** OpenBSD already separates networks with routing domains
  (referenced in 100 files under `sys/net*` and `sys/kern`), so `vnet` would
  not need porting.

## Security history

Of 1,061 FreeBSD advisories, 51 mention jails and 18 security advisories have
"jail" in the topic. Six of those are from 2026:

- [SA-26:02](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-26:02.jail.asc)
  (2026-01-27): jailed root escapes the filesystem root through nullfs mounts
  allowed inside the jail.
- [SA-26:04](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-26:04.jail.asc)
  (2026-02-24): two jails exchange a directory descriptor over a Unix socket,
  "breaking the chroot".
- [SA-26:66](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-26:66.jail.asc)
  (2026-09-29): further filesystem-root escapes with a directory descriptor
  received from another jail.
- SA-26:38 (jail reference-count underflow), SA-26:53 (ktrace privilege
  wrongly validated in jails), SA-26:69 (IPv6 UDP bypasses the jail loopback
  restriction). Topics only; bodies not read.

Older ones show the same classes recurring over twenty years: a global
namespace left shared (routing tables,
[SA-04:12](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-04:12.jailroute.asc);
POSIX shared memory,
[SA-17:09](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-17:09.shm.asc)),
mounting over the jail root
([SA-21:10](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-21:10.jail_mount.asc)),
attach and removal races
([SA-21:04](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-21:04.jail_remove.asc),
[SA-21:05](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-21:05.jail_chdir.asc)),
and device-node rules not applied
([SA-14:07](https://github.com/freebsd/freebsd-doc/blob/5b83d0344d340494519b12543af32059aa670ad5/website/static/security/advisories/FreeBSD-SA-14:07.devfs.asc)).

Side observation: FreeBSD published 94 security advisories in 2026 to date,
against 12 to 33 a year from 2020 to 2025. That matches the rise seen in
OpenBSD ([scope survey](scope-survey.md)).

## What OpenBSD already has that a jail would duplicate

- **Directory descriptors cannot be received under pledge.** `pledge_recvfd`
  in `sys/kern/kern_pledge.c` returns `EPERM` for a directory vnode. The class
  behind SA-26:04 and SA-26:66 is therefore already closed for any process
  under a pledge ceiling, and such a ceiling persists across exec
  (`ps_execpledge` in `sys/kern/kern_exec.c`).
- **Mounting is root-only** and can be denied outright by the pledge ceiling,
  which closes the SA-26:02 and SA-21:10 class as long as nothing in the cell
  is root.
- **Routing domains** give each cell its own routing table and addresses.
- **chroot** confines the filesystem view of a non-root process.

What is missing is the single inherited identity that ties these together and
limits process visibility, and file confinement finer than a chroot.

## Options

1. **A minimal "cell" built from OpenBSD's own parts, with no root inside.**
   Add one inherited, non-removable cell identifier to the process. Enforce it
   at a small set of points: process visibility, signals and debugging;
   descriptor passing across cells; and the lookups pf and resource accounting
   need. Reuse chroot, routing domains, per-cell user IDs and the pledge
   ceiling for the rest. Processes in a cell are never root, so the 264
   `suser()` sites are untouched.
   - For: smallest kernel change; avoids the largest sources of jail bugs
     (jailed root, mounts inside the jail, `vnet`); gives plans 04, 10 and 26
     the identity they need for per-cell filtering and resource caps.
   - Against: anything that needs root inside the cell (installing a system
     package, binding a low port) must go through the broker; it is our own
     design, so there is no upstream to follow and no existing review history.
2. **Port FreeBSD jails.**
   - For: a mature, documented model with nesting, per-jail securelevel and
     resource accounting; familiar to administrators.
   - Against: about 6,400 lines of core code plus a privilege framework
     retrofitted across 264 call sites, all in the kernel's most sensitive
     paths and all re-merged at every OpenBSD release; inherits the bug classes
     listed above.
3. **No new kernel object: per-agent user ID, chroot and routing domain only.**
   - For: no kernel work; available today.
   - Against: file confinement is only as fine as a chroot; processes outside
     the cell stay visible; pf can match a user only for TCP and UDP
     ([plan 10](../plans/10-packet-filter.md)); sub-agents need the broker to
     hand out further user IDs; nothing caps a group of processes.
4. **Virtual machines only.**
   - For: the strongest boundary; no shared kernel.
   - Against: amd64 only, and unverified inside cloud guests.

## Rules any option should carry over from the jail history

- No root, and no mounting, inside the cell.
- Descriptors, and directory descriptors above all, do not cross a cell
  boundary except through the broker.
- Every global namespace is either separated per cell or denied: System V IPC,
  POSIX shared memory, pseudo-terminals, sysctl, routing, device nodes.
- Nested cells are bounded in depth and number, and a child never has more
  than its parent.
- Destroying a cell reliably kills everything in it.
- Network checks cover every protocol and both address families.
