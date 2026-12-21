# Alpha pass report

Written on 2026-12-02 on the branch `alpha`, as stage A9 of the [alpha pass](../plans/alpha-pass.md). PukaraBSD is meant to be a safe system to run AI agents and a small business on. The pass was one fast run through the [order of work](../plans/README.md), made by an orchestrating agent and sub-agents, accepting every default.

**Sources.** The plan; the [decision list](../plans/README.md) (decisions by letter) and the [second audit](../plans/second-audit.md) (findings by number); plans 02, 07, 08, 13, 14, 15, 19, 21 and 26 where a concern needed checking; the drafts in [docs/specs](../specs/README.md); the 28 commits on `alpha` from 7f1bdd3 to d8328bf; and the orchestrator's notes, the agents' reports and the boot-test logs. The last three are kept in the git-ignored `build/` directory and are named here in words.

**Outcome.** The pass met its "done means": [`scripts/alpha/boot-test.sh`](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/scripts/alpha/boot-test.sh) exited 0 with all 17 steps passed in run 20261202T145350Z, and again, after the image was raised to securelevel 2, in run 20261202T151808Z. The final image, with `noexec` mounts and a clean, repeatable build of the prototype kernel, passed in run 20261202T182412Z. A0, A1, A2, A5, A7 and A8 are done; A3, A4 and A6 are done in part. The central lesson: a hash taken when a file is opened proves nothing unless the file cannot change afterwards, and requiring files that cannot change means the host runs only the release.

## 1. Summary
- **What boots.** PukaraBSD 0.0-alpha, under QEMU by emulation (no KVM). UEFI Secure Boot is on with only our test keys enrolled. The root file system is on a softraid CRYPTO volume unlocked by passphrase. Nothing listens and `sshd` is off. 919 listed files are immutable. The running kernel is the prototype (`5b1a5000…`, a clean build that two trees repeat), with cells and load-time verification in enforce mode. The fallback (`c3e8cd86…`) is the 8.0 kernel with our build patches, built in two directories under two host names with the same result.
- **What is kept.** Tooling is meant to be merged after review (answer 4): `scripts/alpha/`, the site set, `upstream/`, patches 0001 to 0003 and the drafts in `docs/specs/`. Everything under `prototype/` and `patches/prototype/` is a prototype, to be written again under decisions AO, Z and AZ.
- **What was learned.** Load-time verification needs files that cannot change, which sends all code not in the release to cells. The build directory reached the kernel three ways, one of them through a compiler pass. OpenBSD's own machinery rewrites what we ship. Agents' briefs and reports both contained errors that only reading the code or running on the target caught.
- **What concerns us most.** The plans call immutability a second layer; the verification list arrives late, from the disk it protects, and fails open; signed objects carry no purpose or release number; OpenBSD's keys stay trusted; refusals leave no lasting record. There is no update path at all.
- **What to decide now** (section 8): the form of the patch series; the immutability rule; whether code from outside the release may ever run on the host; what is checked inside cells; how the list reaches the kernel and what its failure does; the update path.

## 2. What was built (A0 to A8)
| Stage | Kind | Check (from the plan) | Result | Commits |
|---|---|---|---|---|
| A0 Workbench | tooling | The 8.0 image and source tarballs verify against `openbsd-80-base.pub` | Met | 24cc6c1, 46a1fcf |
| A1 Builder guest | tooling | The guest boots and reports 8.0 | Met | 6a14f53, 46a1fcf |
| A2 Rebuild | tooling | Both builds give the same hash | Met, with patch 0003 | 6a14f53, bdcea77 |
| A3 Signing | tooling | The installer refuses a set whose hash is wrong | Met in part; the signed bytes do not name algorithm and key (AI) | 46a1fcf, dbbc47c, 4a0f31d, cfb3bc4, bfec02e, fa9bb41 |
| A4 Tests | tooling | Each gate runs in the boot test | Four gates do; the mitigation check runs at release assembly and only reports | 46a1fcf, dbbc47c, 80f16c6, d3a0cf5 |
| A5 Cells and services | prototype | No signal or sight across cells; a replayed or over-count approval refused; a changed journal line detected; an unlisted host refused | Met | e22b288, 8e219d7, 501860c, d48b5b1; d028b6f, 22de8b1, cccd7d5, 4d45159, 3d47d5f, e14e27b |
| A6 Load-time verification | prototype | A changed copy of a base binary does not run | Met in part; the list loads late in boot, not in early boot | e22b288, 8e219d7, 80f16c6, 501860c |
| A7 Verified boot | tooling | Boots with Secure Boot on; an unsigned loader is refused | Met | 46a1fcf, dbbc47c, d3a0cf5 |
| A8 Installer | tooling | Unattended install; the boot test passes on it | Met | 80f16c6, cfb3bc4, bfec02e, fa9bb41 |

- **A0.** `upstream/` pins the release; OpenBSD's 8.0 keys came by the Git mirror, not the download mirror. `fetch-release.sh` accepts a file only if its hash is in a verified `SHA256.sig` and matches `SHA256.lock`. The refusal paths were not tested.
- **A1.** Unmodified 8.0, installed unattended in 284 s under emulation. The guest has no network device; files cross on small tar disks, and what comes back is treated as untrusted.
- **A2.** Patches 0001 (repeatable `vers.c` and link order) and 0002 (PukaraBSD in the version string; `uname` still answers OpenBSD) still left two trees with kernels of 33447228 and 33459524 bytes. With [patch 0003](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/patches/0003-kernel-build-independent-of-directory.patch) both gave 33447236 bytes, SHA-256 `c3e8cd86c0741274ef3cddf57da0c20e946ff6bf8fc4692d2b9ab02577fe6b61`, and all 2485 objects matched. Only the kernel is rebuilt (answer 1): the userland comes from the signed sets, without the 9 userland errata among the 24 in the archive.
- **A3.** [`make-release.py`](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/scripts/alpha/make-release.py) assembles and signs the release, the site set, the verification list and the set-ID inventory, and signs the boot loader; its output is byte-identical across environments. The install ramdisk holds only our key, and its ways to go on unverified now stop with "PukaraBSD installs no unverified set." The format is drafted in [signed-manifest.md](../specs/signed-manifest.md).
- **A4.** `check-setuid` (suggestion S2), `check-listening`, `check-sysctl` and `check-immutable` run in the boot test. The mitigation check (S1) has 10 findings, all in four upstream toolchain programs, and fails nothing, where S1 fails the build on a regression.
- **A5.** [Patch 0101](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/patches/prototype/0101-cells-and-load-time-verification.patch) gives each process a cell number, inherited and never removed, through the sysctl node `kern.pukara` (number 92). It builds into `GENERIC.MP` without warnings and passes [cells-test.sh](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/prototype/kernel-tools/cells-test.sh) (37 checks). The Rust services, standard library only and confined with pledge and unveil, pass their tests on OpenBSD: broker 53, shared library 11, egress proxy 30, snapshot store 20.
- **A6.** Exec, `mmap` as code and a later change of a mapping to code are checked, in the host only (section 3). There is no path rule, where the stage speaks of a file "on a system path". [`rc.securelevel`](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/scripts/alpha/site/etc/rc.securelevel) hands the list over just before the securelevel rises, where the plan asked for "once in early boot". [vexec-test.sh](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/prototype/kernel-tools/vexec-test.sh) passes 23 checks.
- **A7.** Only our RSA-3072 PK, KEK and db are enrolled, and OpenBSD's `BOOTX64.EFI` is signed with `sbsign`. The firmware refused the unsigned loader ("Access Denied") and started the signed one: the first test that decision BE asks for passed.
- **A8.** [`install.site`](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/scripts/alpha/site/install.site) and the site set give: `sshd` off; nothing listening (`smtpd`'s loopback listener removed, local mail still delivered); root on softraid CRYPTO; every set verified; relinking off; listed files immutable. [`make-image.py all`](https://github.com/Mosaic-Software-SpA/PukaraBSD/blob/ec84cda/scripts/alpha/make-image.py) took 635 s for the first image and about 6.5 minutes for the last.

## 3. Lessons
### Build and reproducibility
- **Test repeatability across directories, not only across hosts and times.** With `vers.c` and the link order fixed, every object still differed between two directories. The path arrived through `__FILE__` strings (758 in the second kernel), debug information, and the names of RETGUARD cookies, which OpenBSD's compiler derives from the source path as given to it; the directory thus changed which functions share a cookie, and the code. `-ffile-prefix-map` alone left only the `__retguard_N` names different; patch 0003 adds a relative link in the object directory. Comparing objects with the varying names blanked out found it: reproducibility problems hide in compiler passes, not only in strings.
- **Repeatability runs start clean**, since make does not notice a changed flag. The prototype kernel was first built incrementally (`008a2ba6…`, the one the runtime test used); a clean build in two trees then gave one kernel, `5b1a5000…`, which differs from the incremental one and is the kernel of the final image.
- **Our own tools were not repeatable either**: `sbsign`'s signing time, the zlib version in compressed bytes, Git state in the release. All three are fixed; the ramdisk output is still not repeatable.
- **The toolchain brings a network stack.** OpenBSD's Rust 1.98.1 package depends on curl, nghttp2, nghttp3 and ngtcp2.
- **Shell scripts fail quietly.** A function called under `||` ignores `set -e`, so a failed build step did not fail the job; ksh reads `012` as octal; `stat`'s `%Lp` is not zero-padded; `find -xdev` from `/` misses `/usr` and `/var`. Each was found by running on OpenBSD.

### Installer
- **OpenBSD's installer already does almost everything** (decision AP holds). The defaults that matter showed only when it ran: the serial speed is 9600, sets come from QEMU's empty CD drive, the disk question comes twice with encryption, and the host name becomes `pukara.my.domain`.
- **It verifies late and rewrites what we ship.** It makes the file systems before it checks `SHA256.sig`. It relinks the kernel at the end of an install, and `reorder_kernel` does so at every boot, so the alpha ships a relink kit that does nothing, under both kernel names. `installboot` puts OpenBSD's unsigned 32-bit loader back. `rc.firsttime` queues `fw_update` and `syspatch -c`; `install.site` removes it.
- **One processor means no `bsd.mp`**, and the builder then built with `-j1`, silently. The install ramdisk is 92% full.

### Signing and Secure Boot
- **OVMF takes RSA-3072 keys and refuses an unsigned loader.** `sbsign` leaves 512 non-zero bytes after the last PE section unsigned (probably the COFF string table).
- **signify alone cannot meet decision AI.** The algorithm tag and key number lie outside the signed bytes (concern 3).
- **OpenBSD's install image is verified as a whole.** It carries `SHA256` but no `SHA256.sig`.
- **Keys sit in more places than expected.** Key rotation has to be designed: the alpha's upgrade path uses the ramdisk's key. 8.0 also generates an MLDSA44-ED25519 host key, so decision BV's "stay Ed25519 as OpenBSD ships them" should be read again.

### Load-time verification and the immutability rule
This is the central lesson.
- **Hashing a file when it is opened is not enough.** The first prototype hashed a file at exec or `mmap` and cached the result by file attributes. The review found that any user on the host could run unlisted code: map their own copy of a listed library as code and then write to it, since pages are read from the file later; or win a race at exec before the check for writers. File times have clock-tick resolution, so the cache could be fooled within one tick on FFS, and an NFS server controls every attribute. Each point was confirmed against the kernel source before anything changed.
- **The fix makes immutability part of the check.** A file passes only if it is listed, cannot change (system immutable flag or read-only mount) and nobody has it open for writing. `install.site` flags all 919 listed files and `check-immutable` checks them. [Plan 21](../plans/21-logging-audit-integrity.md) calls immutable flags and securelevel "a second layer"; the alpha shows they are a precondition.
- **The base works under it.** Under enforce, `ls`, `ps`, `tar`, `sh -c`, `ldd`, dynamically linked programs, `rc.local` and `halt -p` all ran.
- **Nothing else runs on the host, and that is the usability cost.** Every test that copied a program to `/tmp` and ran it broke. The broker's smoke test now runs the shipped workers in place (e14e27b); the set-user-ID copy in `cells-test.sh` is made immutable and kept on `/usr`, since the image mounts `/tmp`, `/var` and `/home` nosuid. An immutable file can be removed only at securelevel 0, so test leftovers stay until single-user mode, and `syspatch`, `sysupgrade` and `sysmerge` fail on flagged files. Any workflow that builds code and runs it in the host context stops. That is by design, since such work belongs in a cell (decision BX), but the design has to plan for it (sections 6 and 8).
- **Gaps remain.** A listed shell runs an unlisted script it is told to read (decision BR). Root can remount a file system read-write at securelevel 2 too, since OpenBSD 8.0's mount code (`vfs_syscalls.c`, `ffs_vfsops.c`) has no securelevel test; that matters only for files that passed because their mount was read-only, and flagged files stay protected. A writable shared mapping made before a file was flagged still works. Anonymous executable memory and the kernels are not covered. Report mode, which logs "would refuse", shows what a workflow needs before enforce is turned on.

### Cells
- **A new system call is costly in OpenBSD.** With `pinsyscalls` it needs libc rebuilt, so the prototype uses a sysctl node. A pledged process that reads the node is killed, or refused if it pledged `error`.
- **A boundary is every path that names a process.** The first prototype hid processes from `ps`, but they could still be reached through `ktrace`, `kern.proc` arguments, working directory and memory map, `kern.file`, the priority calls, `getpgid`, `getsid`, `EVFILT_PROC`, `F_SETOWN`, and `kill`, which answered EPERM instead of ESRCH. Since 8e219d7 such processes do not exist from inside a cell, with two exceptions (5.3), and `fstat` and `netstat` in a cell see no files at all.
- **Root must never enter.** Several of OpenBSD's permission checks test for user ID 0 directly. The kernel now refuses the exec into a cell while any user or group ID is 0, checked after exec has gone single-threaded.
- **Cells do not separate files yet.** With a shared user ID, a process in a cell can write `~/.profile` or `~/.ssh/authorized_keys`. Decision R's user ID per cell closes this.
- **Tests passed for the wrong reason.** Four rules were first tested only as an ordinary user, whom OpenBSD refuses anyway. A negative check passed when the launcher itself failed (8 false "ok" lines in one round). The tool's own refusal of ID 0 hid the kernel's rule until a launcher for tests only let the kernel decide (d48b5b1). A refusal must be checked by its outcome, not by a tool's exit status. A builder guest with one file system hid the image's nosuid `/tmp`. Test on the image's own layout, and give every negative check a positive control.

### Services
- **Confinement shapes the design.** A process with `execpromises` keeps its locked unveil list across exec, so a broker's worker cannot load `ld.so` unless the broker unveiled it. `unveil` only narrows, so the snapshot store needs one confined process per snapshot.
- **The standard library sets limits.** A proxy without third-party code cannot end TLS (finding 15's option 1) or choose a routing domain per socket. Without `openat`-style walking, a snapshot walk can be led out of the workspace by a swapped symbolic link.
- **The broker must check the key's flags.** As plan 26 expects, `ssh-keygen -Y verify` does not require the PIN flag for a plain FIDO key (decision Q). The prototype does not check them yet.
- **A hash chain without an outside anchor cannot see a cut tail** (d028b6f; finding 14). Decision BG's TPM anchor matters more for evidence than against replay.
- **Linux first costs a second round.** Code that passed on Linux needed fixes on OpenBSD, where each crate took 2 to 7 minutes to build in the emulated guest.

### Emulation
- **No KVM, and the slowdown was never measured** (the plan estimated ten to thirty times). One kernel tree took 1327 to 2590 s; boot to login takes 36 s with disk encryption.
- **QEMU crashed five times**: three assertion aborts in multi-threaded TCG while the installer probed virtio disks, and two during the ramdisk work. One retry from a fresh layer suffices. A script must tell an emulator crash from a guest failure, and a fixed wait shows a Secure Boot refusal only as a timeout.

### Running the pass with agents
- **Network probes became approval prompts.** Probing mirrors from the sandbox queued 8 approvals on the host besides the one needed. An agent's probe is a question to a person, and plan 26 names approval fatigue as a risk.
- **Briefs were wrong.** The gates brief said a failure of `install.site` does not stop the installer; it does. The image brief gave one answer to a disk question that comes twice. The A2 brief expected `-ffile-prefix-map` alone to be enough. The boot-test contract counted manifest lines where the kernel counts distinct hashes.
- **Reports and commits were wrong.** 501860c counted 34 checks where there were 33 (corrected in d48b5b1). The committed `vexec-test.sh` contradicted the code. The broker's README says there is no repair tool, and `repair` exists. `make-release.py` claimed its signature comment met decision AI, and its first version left 11 of the 43 set-ID files out of the inventory its own gate checks against. The specification drafts described 0101 as it was before 8e219d7, until 1d77716.
- **What caught them:** reading the code, an independent recount of the sets (9698 files), checking each review finding against the kernel source, and running on the target. Decision AZ already treats an automated reviewer's findings as claims; briefs and agents' reports need the same treatment.
- **Logs catch secrets.** The guest helper logged every line sent to the console, passwords included, until secrets got a path of their own. Each image run's logs were then searched (50 files), and the search was tested with a planted secret split across a 4 MiB boundary.

## 4. Problems met
Ordered by importance; trivia dropped.

| # | Problem | Lesson |
|---|---|---|
| 1 | Any host user could get past the first load-time check (map, then write; a race at exec; a cache keyed by times) | Only files that cannot change may run; a hash at open proves nothing alone |
| 2 | The first stand-in release carried one kernel as both `bsd` and `bsd.mp`: the first full boot test failed `vexec` and `cells`, while `kernel-identity` passed | A check against the release's own record cannot tell which kernel should be there |
| 3 | Two directories gave two kernels | Test repeatability across directories; compare objects with varying names blanked |
| 4 | The installer and `reorder_kernel` relink the kernel and replace ours | What we ship must survive the base system's own rewriting |
| 5 | The installer erases the disk before it verifies | Verify before touching the disk |
| 6 | OpenBSD's keys stay trusted; `rc.firsttime` queues `fw_update` and `syspatch -c` | The installed system must trust our key alone |
| 7 | The installer could go on with an unverified set | Every set, the site set included, is in the signed list, with no way past it |
| 8 | 11 of 43 set-ID files missing from the first inventory | A gate is only as good as its list; count independently |
| 9 | Tests that ran copies from `/tmp` fail under enforce | Under enforce the host runs only the release |
| 10 | One processor: no `bsd.mp`, a build with `-j1`, silently | Check the build environment and the outputs it must produce |
| 11 | Tests that passed for the wrong reason | A positive control for every negative check; test on the image's layout |
| 12 | The image ran at securelevel 1, where plan 02 and decision AB say 2; fixed in d8328bf | Gates must check the plans' values, not the upstream default |
| 13 | Our tools' output was not repeatable | Check every output twice, from different environments |
| 14 | Shell errors in jobs and gates | Run every script on OpenBSD's own tools before trusting it |
| 15 | Tests written on Linux failed on OpenBSD | Done means done on the target |
| 16 | Passwords in console logs | Secrets need their own path; search logs after every run |
| 17 | QEMU aborts, five in all | One retry, and tell an emulator crash from a guest failure |
| 18 | Probes queued approvals on the host | An agent's probe is a prompt for a person |
| 19 | Drafts went stale, and shared files changed under running builds | Pin each build's inputs by hash; date a draft against a commit |

## 5. Security concerns the plans do not cover yet
A concern is in 5.1 only if the plans do not cover it; where they do, it is in 5.2 with what the alpha adds. Concerns about the design come first, ranked, because they outlast the prototypes; 5.3 covers the prototypes.

### 5.1 The design, ranked
**1. Load-time verification depends on files that cannot change, and the plans treat that as optional.** *What:* a hash taken at open does not bind the pages run later, so the check holds only while listed files are immutable or on a read-only mount, and unwritten. *Why:* decision K (revised) is what keeps an agent, or any shell user, from running its own code on the host. *Seen:* the review of 0101; fixed in 8e219d7, tested in 501860c and the final boot test. *Plans:* plan 21 calls flags and securelevel "a second layer"; finding 5 meets the flags only as an obstacle to updates. The image first ran at securelevel 1, where plan 02 says "securelevel >=2 default after boot" and decision AB "Keeps securelevel 2"; it was raised to 2 during the pass (d8328bf, run 20261202T151808Z). The concern stands: plan 21 still treats the flags as optional. *First step:* decision 2 in section 8.

**2. The verification list arrives late, from the disk it protects, and fails open.** *What:* `rc.securelevel` loads it just before the securelevel rises, after the network, pf, `syslogd` and `ntpd` have started. A missing tool, a kernel without the check, a wrong mode file or a bad signature leaves the system unchecked, with one console line. Root code that runs earlier (`rc.conf.local`, a `!` line in `hostname.if`) can load its own list first. List, signature, key and the unsigned mode file all come from the disk, and the list is read again after `signify` has checked it. *Why:* a foothold that runs first, or deletes one file, switches the protection off. *Seen:* `rc.securelevel`; the boot console ("pukara: 919 hashes given to the kernel", then "kern.securelevel: 0 -> 1", run 20261202T145350Z). *Plans:* decision BS takes lists in "only at early boot", and plan 14 has the boot loader verify; none says who loads the list or what a failure does. *First step:* decision 5.

**3. Signed objects carry no purpose and no release number.** *What:* one key and one line format sign the release manifest and the verification list, so each verifies as the other, and an older list as well as the current one. Algorithm and key lie outside the signed bytes. *Why:* swapping signed objects is a quiet downgrade on a machine meant to run unattended. *Seen:* the first two lines of `SHA256.sig` verify as a list. *Plans:* finding 3 (a release number, against rollback) and decision AI (the algorithm); nothing separates objects by purpose. *First step:* signed header lines naming purpose, release, algorithm and key ([signed-manifest.md](../specs/signed-manifest.md) question 1; [load-time-verification-list.md](../specs/load-time-verification-list.md) question 1).

**4. OpenBSD's keys stay trusted on the installed system.** *What:* `/etc/signify` keeps them, so `syspatch`, `sysupgrade`, `fw_update` and `pkg_add` trust OpenBSD. Only the removal of `rc.firsttime` keeps the first boot from running two of them, and `sysupgrade` refuses our release only because no OpenBSD key verifies its signature. *Why:* a second root of trust, outside the project, for code that runs as root. *Seen:* the signing review. *Plans:* plans 14 and 15 say what we sign, not that the upstream keys and tools go; finding 12 removes `fw_update` from the installer only. *First step:* drop OpenBSD's keys, and remove or replace those tools until our updater exists.

**5. Refusals leave no lasting record.** *What:* pledge violations go to the process's terminal; load-time refusals go to the kernel message buffer, at most 10 lines a second; the kernel's refusal of ID 0 at cell entry is not logged; process accounting is off by default (`accounting=NO`). *Why:* the owner of a business machine needs to know what an agent tried, and the record is the evidence that the controls work. *Seen:* the userland and kernel reports; d48b5b1. *Plans:* plan 21's audit events (exec, credential use, elevation, policy changes, egress denials) and findings 14 and 26 name none of these refusals. *First step:* name them in plan 21 and send them to one stream. Meanwhile, accounting would mark processes killed for pledge or unveil violations (`APLEDGE`, `AUNVEIL` in `sys/sys/acct.h`; judgement, not tried).

**6. Workers can do more than the approval shows.** *What:* a worker that is a script is approved by its own hash, which covers neither `/bin/sh` nor the tools it finds on `PATH`. Worker output returns to the cell unreviewed. A timeout kills only the direct child. *Why:* each gap widens what a person's signature authorises. *Seen:* the broker report. *Plans:* plan 26 identifies the requester "by its cell label, from the kernel", and findings 18 to 21 cover what an approval binds; how a worker is built, stopped and answered is not covered. *First step:* [broker-protocol.md](../specs/broker-protocol.md) questions 1, 2, 8 and 9 (workers confine themselves; static binaries or the whole closure hashed; process groups; only a status from a closed list goes back).

**7. The egress proxy has gaps beyond finding 15.** *What:* names that are addresses (`127.1`, `2130706433`, `0x7f000001`) and IPv4 inside IPv6 need one form before matching. A name must be resolved after the list check, and the address checked again. A removed line leaves open tunnels open. 64 tunnels need about 140 descriptors, where the daemon login class gives 128. A cell is whoever reaches its listener. *Why:* the proxy is a cell's only way out (decision R). *Seen:* the proxy report. *Plans:* finding 15's option 1 covers TLS, internal addresses and the host's own range only. *First step:* add these rules to the proxy specification that finding 15 proposes, with the cell's identity from the routing domain or the kernel.

**8. A cell can turn its snapshots against the system.** *What:* a symbolic link swapped during the walk leads it out of the workspace, so a restore can hand over another cell's file. A fifo hangs the walker. A fifo, a socket, a file with mode 000, a file that keeps changing or a tree over the caps makes the snapshot fail, which switches rollback off if the operation goes ahead. A restore brings back protected files, such as a hook the person removed. *Why:* finding 27 takes a snapshot before each cross-boundary operation, so the snapshot is part of the boundary. *Seen:* the snapshot store report. *Plans:* plan 07 (decision P) and finding 27 cover pruning and sharing only. *First step:* walk by descriptor without following links, confined to one cell; a failed snapshot refuses the operation; a restore skips protected files.

**9. A cell is only as strong as the least-checked path that names a process.** *What:* the first prototype missed ten kinds of path. The caller names the cell number, so joining a cell is creating it; any root process outside a cell may create one; the table of dying cells holds 64 and empties only at reboot. *Why:* OpenBSD adds such paths over time, and any release merge can add one. *Seen:* the kernel review; [cell-interface.md](../specs/cell-interface.md). *Plans:* decision S and plan 26 say what a cell is denied; nothing keeps an inventory of the paths that look up a process across merges. *First step:* that inventory, with a test per path (judgement); the model of decision BT; the cell draft's questions 2 to 5 as recommended.

**10. Refusals cost writes, and the journal format is not versioned.** *What:* every bad signature costs the broker a synced journal write. The proxy writes a synced line per refusal with no size limit, and a full file system stops the cell, and the broker too if they share it. The journal's format number is never read, so an old journal is replayed under today's rules. *Why:* refusal paths become a lever against the approval path. *Seen:* the broker and proxy reports. *Plans:* findings 14 and 26 cover rotation and budgets only. *First step:* broker-protocol questions 6 and 7 (a checked format number and checkpoint; one refusal record per request and code); logs on a file system of their own (judgement).

**11. The build toolchain's dependency closure.** *What:* Rust from OpenBSD's packages brings curl, nghttp2, nghttp3 and ngtcp2 into the builder. *Why:* decision W makes Rust a build dependency of base, so the whole closure is trusted at build time. *Seen:* the package fetch (46a1fcf). *Plans:* plan 15 and decision AH curate and sandbox, but nothing reviews the closure. *First step:* record each toolchain's closure in the lock file and review it (judgement).

**12. A panic stops in the kernel debugger** (judgement). `check-sysctl.sh` keeps OpenBSD's `ddb.panic=1` "so that a change is seen", so a panic leaves the machine in `ddb` on the console: stopped, for a headless machine, and open to whoever holds the console. No plan mentions `ddb`.

**Lower.** `installboot` restores OpenBSD's unsigned `BOOTIA32.EFI` (x64 firmware never runs it). `sbsign` leaves 512 bytes unsigned. `install.resp` stays in `/var/log` (mode 600, no passwords).

### 5.2 Covered by the plans, with what the alpha adds
- **Install before verify.** Plan 14 has the installer verify "before writing"; plan 19 says before a set "is unpacked". OpenBSD's installer meets only the second, and the tamper check left an emptied disk.
- **Rollback** (finding 3): nothing in the alpha carries a release number.
- **Update path** (finding 5): none exists. `syspatch`, `sysupgrade` and `sysmerge` fail on flagged files until securelevel 0, and the upstream tools would bring OpenBSD's binaries (concern 4).
- **Recovery** (finding 4): the `bsd.base` fallback boots with no verification at all; single-user mode, at securelevel 0, can clear every flag.
- **Kernels** (plan 14, stage 4, left out of A7): `/bsd` and `/bsd.base` are neither listed nor flagged, because rc changes `/bsd` at every boot, and nothing checks them after installation. Nothing checks `bsd.rd` before it runs.
- **Install kernel** (finding 37): the release's `bsd.rd` is OpenBSD's own `RAMDISK_CD` binary with our ramdisk, and that ramdisk is 92% full, which bears on the size cost of option 1.
- **Interpreters** (decision BR): the gap is confirmed at run time. **Journal anchor** (decision BG, finding 14): a cut at a record boundary verifies.
- **Firmware** (finding 12): the first-boot fetch is gone with `rc.firsttime`; the guest needs no firmware, and real machines will.
- **Mounts** (plan 07: "default mounts nosuid,nodev,noexec where applicable (/tmp,/home,/var)"; plan 26: "/home stays noexec,nosuid,nodev"): met at the end of the pass. `install.site` adds `noexec` to the fstab lines of `/tmp`, `/home` and `/var`, which the installer had mounted `nodev,nosuid`. The tests moved to `/usr`, which allows execution. The boot test (run 20261202T175242Z) shows all three mounted `nodev,noexec,nosuid`, and the kernel's own refusal of a changed program (EPERM, counted) still passes (section 7).
- **Errata** (finding 33): the 9 userland errata are not on the image, because only the kernel is rebuilt.

### 5.3 The alpha's own prototypes
Expected, and recorded so that none is carried into the real code.
- **Keys and layout.** The test keys' secret halves lie unprotected on a development machine, as the motd says; sandbox commits are unsigned. With one processor the installer would install the kernel without the prototype, and the system would run with neither verification nor cells, saying so in one console line (`install.site` documents this).
- **Kernel.** Nothing is checked inside a cell, including the exec that enters one. `ktrace` and `F_SETOWN` answer EPERM across the boundary where `kill` answers ESRCH, so they still show that a process exists, which the patch header does not admit. The parent, group and session IDs in `kern.proc` and the process IDs in `kern.sysvipc_info` can name host processes; System V IPC and POSIX shared memory are shared. A tracer keeps its control after entering a cell. Only the launcher closes descriptors and starts a session; passed descriptors cross either way, where decision R closes inherited descriptors and asks for a pseudo-terminal of the cell's own, and plan 26 lets none cross except through the broker (cell draft, question 6). An exec into a cell skips the process cap, and threads are not counted. Report mode still refuses a `PROT_EXEC` mapping through a descriptor that may not read, with no log line and no count. A refused `mmap` is logged as "mmap of ?", without the file. Up to 1 GiB is hashed with the kernel lock held. An unlisted `ld.so` kills the process after exec's point of no return. A process whose only ID 0 is the real or the saved one is untested.
- **Broker.** It takes the cell as a name in the request. Its signature-path check is lexical and follows symbolic links. It writes the request file before the journal record. A result can be lost.
- **Shared library.** Its journal check reads a missing file as an empty journal (both services check first) and keeps every record in memory.
- **Proxy.** No TLS. Its confinement lets it read the whole file system (`unveil r /` in its smoke output; judgement: narrower is probably possible).
- **Snapshot store.** One process per snapshot, a full manifest each time, orphan chunks.
- **Tooling.** The mitigation check fails nothing. `builder.py` answers "Continue without verification = yes" for OpenBSD's own image: right for the builder, and it must never reach a PukaraBSD install (the ramdisk refuses it anyway).

## 6. Features to add early
What the full system needs to be usable as it is. *Sources* marks what the plans or the pass support; *judgement* marks what this report reads into them.

1. **Cells as the normal place for work.** Under enforce the host runs only the release, so people's work and agents' work both happen in cells. Needed: a person's cell (finding 24, option 2), started by one command, with a terminal attach that a cell cannot imitate (finding 28); the lasting workspace per cell of decision AB, which does not exist yet; and installing a tool into a cell, which decision BS makes a reboot that stops every cell (plan 21's refinement (b) is what to look at again). *Sources:* decisions R, AB, BS, BX; findings 24, 28. *Judgement:* if the business also serves mail or a web site from this machine, the plans have no place for a service that takes connections: agent cells take no inbound, and the host runs only the release.
2. **First boot and administration.** The image has no way in but the console: `sshd` is off, and the two instances of decision AG do not exist. Plan 19's first-boot step (enrol the FIDO2 keys, choose the approval path) and plan 13's key-only administration for headless images come early, since tier 1 is headless (decision AS). *Sources.*
3. **The owner's own software on the host.** A script the owner writes does not run there. Plan 21's route is an approved operation whose entry takes effect at the next boot. A local signing key would avoid the reboot, but a key usable on a running system is usable by whoever holds root there, which decision U avoids by locking its key after early boot. *Sources:* BX, plan 21; *judgement:* the key's risk. See decision 3.
4. **An update path.** None exists. Finding 5's recommended option stages an update while the system runs and applies it in early boot, before the securelevel rises; the alpha's release and image scripts are a start on the release side. *Sources.* *Judgement:* until then, a documented maintenance boot at securelevel 0 that installs a signed release over the old one.
5. **Firmware without the network:** a firmware set we sign, listed in the release manifest as host data (finding 12, option 1). *Sources.*
6. **Unlocking the disk without a person at the console.** Every boot asks for the passphrase on the console. With a reboot for every update (finding 5), a headless business machine needs a person at each one (finding 33). `bioctl(8)` can unlock a CRYPTO volume with a key disk (`-k`); TPM sealing comes when the driver exists (decision AF, plan 08). *Sources.* *Judgement:* a key disk moves the secret to a device that must be kept apart from the machine; a trade to state, not a default.
7. **A lasting record of refusals** (concern 5): one hash-chained stream with a reader. *Sources:* plan 21, findings 14 and 26. *Judgement:* a status command that prints the release, the kernel's hash, the verification mode, the refusal count and the cells, which the boot test already collects.
8. **Recovery and maintenance.** The `bsd.base` fallback works, and only securelevel 0 clears immutable flags. Finding 4 recommends a separate measured recovery boot that always asks for the passphrase and can only re-enrol keys and reinstall. *Sources.*
9. **Verify before touching the disk:** check `SHA256.sig` and every set on the medium before partitioning. *Sources:* plan 14.
10. **Mounts as plan 07 says:** `noexec` on `/tmp`, `/home` and `/var`. Done at the end of the pass: the tests run from `/usr`, and the boot test (run 20261202T175242Z) checks the mounts. Decision AB's workspace file system is still to build. *Sources.*
11. **Name and identity.** Much still says OpenBSD: the installer's welcome, the install kernel, the firmware boot entry, the loader banner, the banner before login (the plan wanted the login banner to say PukaraBSD) and `uname`. Decision AT still needs a trademark search before a release. *Sources.*
12. **The boot test as the gate for every change.** It builds nothing, needs no network, and exits 0 only when the whole chain holds. Where CI runs is an open choice in the decision list. *Judgement.*

## 7. Open choices taken by default, and departures
The plan's rule was to take the option listed first. Where a prototype took another, the table says so. None of these is decided: each stays open until the maintainer decides. Open choices the pass did not meet are not listed.

| Choice | Option taken | First? | Where |
|---|---|---|---|
| Where the guests run (answer 1) | In the sandbox, by emulation | yes | `scripts/alpha/` |
| How OpenBSD's source enters (answer 2) | Patch series over a pinned release | yes | `upstream/`, `patches/` |
| How far into the kernel (answer 3) | Thin slice, kernel prototypes included | yes | `patches/prototype/` |
| What the branch is (answer 4) | Mixed | yes | `prototype/` |
| Hash at open or at page-in (list draft, question 4) | Option 1 in part: immutable flag or read-only mount, nobody writing, securelevel 2 (d8328bf); no limit to local file systems | in part | 0101, `install.site`, `rc.securelevel` |
| Scope of the check (finding 13) | By who runs: listed hashes from any path, in the host only | in part | 0101 |
| Mode at boot | Enforce | | `make-release.py` |
| How the list reaches the kernel (question 2) | None of the options: `rc.securelevel`, late | no | `rc.securelevel` |
| What a failure does (question 3) | Go on, loudly | no | `rc.securelevel` |
| What an entry says (question 5) | Hash only | no | `make-release.py` |
| Cell interface (cell draft, question 1) | Sysctl node | no | 0101 |
| Cell numbers (question 2) | Named by the caller, never reused | no | 0101 |
| Who creates a cell (question 3) | Root outside every cell | no | 0101 |
| A dying cell's number (question 4) | Retired until reboot, table of 64 | in part | 0101 |
| How the broker learns the cell (question 5) | A name in the request | no | `prototype/broker` |
| Egress proxy (finding 15) | Option 2, plus option 1's internal-address rule | no | `prototype/egress-proxy` |
| What an approval binds (finding 18) | Option 1 in part: namespace `pukara-approval-v1`, epoch, nonce; a random instance id for the machine; one key | in part | `prototype/broker` |
| Standing policy (finding 21) | In effect option 2: none | no | `prototype/broker` |
| Secure Boot keys (finding 7) | Our keys only | in part | `make-test-keys.sh` |
| Firmware (finding 12) | No set; the first-boot fetch removed | in part | `install.site` |
| Install kernel's flags (finding 37) | OpenBSD's own binary, without the record option 2 asks for | no | `make-ramdisk.sh` |
| Manifest format (manifest draft, question 1) | Plain signify | no | `make-release.py` |
| OpenBSD's signature with the release (question 4) | Not carried | no | `make-release.py` |
| `smtpd` | Loopback listener removed | | `make-release.py` |
| Kernels in the release | `bsd` the repeatable base, `bsd.mp` the prototype | | `make-release.py`, `install.site` |

Departures from recorded decisions: the plan's table, then those the pass added.

| Decision | What it says | What the alpha does |
|---|---|---|
| AO, BT | Specifications before code; models | Drafts beside the code; no models |
| AN | Each step starts when the one before works | Thin slices of every step |
| N | A reproducible rebuild of a whole release | The kernel only |
| I, J | Sanitizer kernel and syzkaller before cells | Left out |
| BP | Every tier-1 architecture at once | amd64 only (no longer a departure since 2026-12-08, when CG revised BP so that tier 1 is amd64) |
| U, BA, BW | Signed relinking | No relinking |
| AJ, Q | FIDO2 keys with PIN and touch | Software Ed25519 keys |
| Z, AZ | Review rules for the trusted base | Not applied to prototype code |
| B (added) | Security errata as they appear | The 9 userland errata are not applied |
| AI (added) | Every signed object names its algorithm | Algorithm and key outside the signed bytes |
| AO (added) | "The cell system calls" | A sysctl node (`pinsyscalls`) |
| BS, plan 21 (added) | Package entries valid only inside a cell; only workspace files exempt | Nothing checked inside a cell |
| BS, A6 (added) | Lists taken in only at early boot | Loaded late by `rc.securelevel` |

Two departures were found and fixed during the pass, so they are not in the table: securelevel 1, against plan 02 and decision AB (fixed in d8328bf), and mounts without `noexec`, against plans 07 and 26 (fixed at the end of the pass; boot test run 20261202T175242Z).

## 8. Decisions to put now
Recommended option first.

**1. How OpenBSD's source lives in this repository.** Answer 2 settled this for the alpha only; the plan puts it to the list now. Evidence: patches 0001 to 0003 are small and readable (0003 is one diff to one makefile) and apply cleanly to a tree from `sys.tar.gz`. Patch 0101 was written in a scratch git tree and exported as one diff of 1,520 lines; 8e219d7 changed 722 of them, which a reviewer reads as a diff of a diff. Patch 0003 changed while another agent's build used it.
1. **Keep the series as the record, and generate a git tree from it for development (judgement).** A script builds the tree from the locked tarballs and the series; work happens there and is exported back; each build records the series' hashes. *For:* answer 2's gains stay (a small repository; a reviewer reads exactly our divergence; a release merge is the series applied again), with history while working. *Against:* two forms of each change; the export needs discipline; a change to a patch is still a diff of a diff.
2. **Import the 8.0 tree.** *For:* ordinary history, blame and review for kernel work. *Against:* about a hundred thousand files in one commit that nobody can review; release merges become large.
3. **A second repository for the tree.** *For:* history without filling this repository. *Against:* a second repository to protect (Z, AV, BQ) before any code exists.

**2. The immutability rule as the verification design** ([list draft](../specs/load-time-verification-list.md), question 4).
1. **Keep the rule at securelevel 2, where the image already runs (plan 02, decision AB), and close the read-only-mount half: refuse a read-write remount of a file system holding passed files, or accept only the flag.** *For:* closes the bypasses found; 23 checks pass; the base runs unhindered. *Against:* no host file changes on a running system; every update needs early boot or securelevel 0 (finding 5); developers work in cells.
2. **Per-page hashes checked at page-in.** *For:* no gap, and files may change. *Against:* a hash tree per file and file-system work.
3. **Accept the gap.** *For:* no cost. *Against:* any host user can run unlisted code.

**3. Whether code from outside the release may ever run on the host** (list draft, question 7).
1. **Only the release list and the machine-signed record, both taken in at early boot, where an approved machine-local entry is added and its file flagged (BX; plan 21's open choice, option 1); everything else runs in a cell.** *For:* what may run on the host cannot grow on a running system (BS). *Against:* every change to host code waits for a reboot; until the record exists, nothing made on the machine runs on the host.
2. **An owner's key may add entries on a running system** (an approved operation, or a local signing key). *For:* the owner's tools on the host without a reboot. *Against:* a key usable at run time is usable by whoever holds root (judgement); it reopens the closed table, against BS; a flagged file still needs securelevel 0 to replace.
3. **A machine declared for development runs in report mode, recorded under BN and shown at every login.** *For:* building and running on the host works. *Against:* the check proves nothing on that machine, and the mode is easy to leave on.

**4. What load-time verification checks inside a cell.**
1. **Decision BS and plan 21 as written: release and package entries are checked in a cell, and the cell's own workspace files are exempt (finding 13, option 1).** *For:* a cell cannot run a changed copy of a system tool, and package lists mean something. *Against:* the kernel must tell workspace files from others, by mount or by label.
2. **Nothing inside a cell (the prototype).** *For:* simple; agents run whatever they build. *Against:* BS's "valid only inside a cell" then says nothing.

**5. How the list reaches the kernel, and what a failure does** (list draft, questions 2 and 3).
1. **The boot loader loads, verifies and measures the list and hands it over before `init`; a failure stops the boot and offers recovery.** *For:* nothing runs unchecked first; fails closed. *Against:* needs boot-loader verification and the TPM driver, neither of which exists; a broken list means recovery (finding 4).
2. **The kernel verifies the list itself before `init`, and a failure enforces a small built-in recovery list.** *For:* no loader change; the machine stays reachable. *Against:* signature code and file reading in the kernel; a second list to keep right.
3. **Today's form.** *For:* always boots. *Against:* fails open, late, with its anchor on the disk.
*Judgement:* until option 1 exists, stopping the boot on failure costs little and removes the fail-open path.

**6. The update path** (finding 5), now that the alpha shows there is none.
1. **Stage updates on the running system and apply them in early boot, before the securelevel rises, verified against the key built into the verifying stage.** *For:* no privileged writer on a running system; fits the immutability rule. *Against:* a reboot per erratum, which stops every cell and, with the passphrase, needs a person (finding 33).
2. **Two system partitions, switched by the boot loader.** *For:* a failed update falls back. *Against:* the inactive partition cannot be written at securelevel 2, so the write still happens in early boot; twice the disk.
3. **Flags on a subset only.** *For:* fewer reboots. *Against:* contradicts option 1 of decision 2: only the hash would stand between a running root and execution.

## 9. Where the pass ended
The plan's "done means" was first met at about 15:05 UTC; the last boot test, on the final image, ended at about 18:30 UTC. The first full boot test (run 20261202T140035Z) had passed 15 steps and failed 2, `vexec` and `cells`, because the stand-in release carried the kernel without the prototype as both kernels. What followed:

1. **The repeatable base kernel** (bdcea77): two trees under two host names gave the same kernel, `c3e8cd86…` (section 2).
2. **The prototype kernel at run time** (501860c, d48b5b1). Kernel `008a2ba6…` booted six times in the builder (4 emulated CPUs, 4 GB, securelevel 1) without a panic and needed no change. The fixes were in the tool, which treated `closefrom`'s EBADF (nothing to close) as an error, and in `cells-test.sh`: three wrong checks, and a set-user-ID copy adapted to enforce and to the image's nosuid mounts. A launcher for tests only then let the kernel's own refusal of user ID 0, group ID 0 and supplementary group 0 be seen: all three refused with EPERM before the command ran, and not logged. `cells-test.sh` passed 37 of 37 with verification off and again under enforce; `vexec-test.sh` passed 23 of 23, twice in one boot.
3. **Integration.** The userland was built and tested on OpenBSD from the final tree in 347 s, with no pledge violation. `make-release.py` assembled the real release in 5.3 s: `bsd` is `c3e8cd86…` and `bsd.mp` is `008a2ba6…`; 919 listed files, 43 set-ID files, 10 mitigation findings, all in the upstream toolchain; `SHA256.sig` `383e03eb…`. `make-image.py all` took about 6.5 minutes: medium 164 s, installer 131 s, first boot 49 s (passphrase prompt at 1 s, login at 39 s), tamper check 34 s, passed.
4. **The boot test, run 20261202T145350Z: exit 0, no step failed.**

| Step | Result | Evidence |
|---|---|---|
| preflight | PASS | Image, secrets and release present; expected kernel `008a2ba6…`, base kernel `c3e8cd86…` |
| secure-boot-refuses-unsigned | PASS | "Access Denied" after 1 s; the signed loader reached `boot>` after 1 s |
| boot | PASS | Passphrase asked after 1 s, `sr0a:/bsd` after 6 s, `login:` after 36 s |
| kernel-identity | PASS | "PukaraBSD 0.0-alpha+prototype"; `/bsd` is `008a2ba6…` |
| installer-verified | PASS | `/var/db/installed.SHA256` is the expected `528f518a…` |
| defaults | PASS | `sshd` flags `NO`, no `sshd` process; `/` on a CRYPTO volume |
| gate: check-immutable | PASS | 919 immutable files, all listed |
| gate: check-listening | PASS | Nothing listens on a network address |
| gate: check-setuid | PASS | 43 set-ID files, all in the inventory |
| gate: check-sysctl | PASS | Ten values, `kern.securelevel=1` to `ddb.panic=1` |
| vexec | PASS | Enforce with 798 hashes from 919 lines; a changed copy of `/bin/echo` refused ("Operation not permitted"); `vexec-test.sh` passed |
| cells | PASS | `cells-test.sh` passed, the kernel's refusals of ID 0 included |
| prototype: broker | PASS | Smoke test, 19 checks |
| prototype: egress proxy | PASS | Smoke test, 17 checks |
| prototype: snapshot store | PASS | Smoke test, 17 checks |
| shutdown | PASS | QEMU exited 7 s after `halt -p` |
| base-kernel-fallback | PASS | `/bsd.base` (`c3e8cd86…`) booted, `login:` after 30 s; `vexec-status` fails, as it must |

5. **Securelevel 2** (d8328bf). The image had run at 1, OpenBSD's default, until the specification update (1d77716) found it. `rc.securelevel` now raises the level to 2 after it has loaded the list and raised the mode, and `check-sysctl.sh` wants 2; a failure to raise it is printed and does not stop the boot. `make-image.py all` took 6 m 31 s, with the tamper check passed. Boot test run 20261202T151808Z exited 0 with all 17 steps passed in 3 m 50 s, and the sysctl gate printed "ok: kern.securelevel=2" after the prototype kernel booted. Its 17 rows match the table above, except that `check-sysctl` shows `kern.securelevel=2`, the rebuilt release's list is `203c5925…`, and `bsd.base` reached `login:` after 31 s.

6. **Noexec mounts** (a58953c). `install.site` adds `noexec` to `/tmp`, `/home` and `/var`, as plans 07 and 26 say; the tests that execute files moved to `/usr`, and the boot test's defaults step now checks the three mounts (run 20261202T175242Z, exit 0, all 17 steps passed). Decision AB's workspace file system is still to build.

7. **A clean, repeatable prototype kernel.** On a fresh layer, two trees gave the same kernel, `5b1a50007f49e33d36413b795f673373c9b62eed6cd1713c0b5ac2e363a356d0`, in 3307 s, with no compiler error or warning, from the committed series (0001 to 0003 and 0101). It differs from the incremental `008a2ba6…`. The final release carries it, and the boot test passed on that image: run 20261202T182412Z, exit 0, all 17 steps passed, at securelevel 2 with `noexec` mounts, the kernel's refusals of ID 0 in a cell included.

**Still open at the end.**
- **Evidence.** The commits are on the `alpha` branch. The release, the image and the boot-test logs are in the git-ignored `build/` directory, and the run id names the log.
- **Choices.** Every choice in section 7 stays open, and the decisions in section 8 are to be put.
