# Third audit: the work so far, against the plan and against its use

2026-12-03. The maintainer asked seven questions after the alpha pass. This audit answers them. It covers all the work so far: the plans, audits and research on `main`, and the alpha pass on `alpha`. The pass made 32 commits between 2026-12-02 00:48 and 2026-12-03 00:40 UTC and added 20,694 lines in 95 files:
- a kernel patch of about 1,000 lines over 18 files;
- about 11,000 lines of Rust in three prototype services;
- 5,400 lines of build and test tooling.

Six agents that took no part in the work each audited one question from the repository, the logs and the 8.0 sources. The orchestrating agent checked their main claims; section 8 lists the checks and what they corrected. The agents' full reports are working files in the git-ignored `build/work/reports/audit-*.md`.

Nothing here was decided when this was written. Each recommendation is a set of options, recommended first, ready for the decision list. The options were then tried one by one ([option trials](../research/option-trials.md)), and on 2026-12-08 the maintainer decided twenty-one of them: decisions BY to CS in the [decision list](README.md). Each is marked below as "Decided"; where the trials went against this audit's recommendation, the mark says so. Observations about OpenBSD's own code are not described here (decision AR).

## Short answers

1. **How the implementation matched the plan.** The alpha pass met its own plan as written: on the final image the boot test passed every step (run 20261202T182412Z: 17 passed, none skipped, exit 0). Six of its ten stages are met and three partly met. Against the project's plan it is a thin slice. It ran all seven steps of the order of work (decision AN) at once instead of each after the one before. It left out step 3, the sanitizer kernel and fuzzing, at the maintainer's instruction, and it wrote the specifications after the code. Every departure from a whole decision is recorded; nine smaller ones are not. The boot test is weaker than the write-up says.
2. **How much of each step was done.** 33 of the plans' 106 commitments (31%) have some implementation, and 12 of them are in the image and checked by the boot test. Of the 86 decisions:
   - 6 are implemented;
   - 26 are partly implemented;
   - 18 are departed from, with a record;
   - 23 are not started;
   - 13 are process, legal or naming.

   Plan 26 is furthest along, with 5 of 7 commitments. Plans 05, 09, 10, 11, 15, 16, 17, 18, 22, 24 and 25 have nothing.
3. **What is untenable for the use.** The plans describe a headless agent server run from another computer; the business wants the staff's daily machines. Seven things block daily use:
   - no desktop plan;
   - no update path;
   - no place for people's own code;
   - no signed release can reach staff while no money is spent;
   - approvals need tokens that cannot be bought;
   - laptops without sleep or Wi-Fi;
   - outbound traffic denied to people, not only to agents.

   Others cost too much for one maintainer: three architectures at once, a reboot for every new tool, and two agent ports rebuilt by hand.
4. **Discoveries the plan did not account for.** The agents recorded 85; most are not in the plans and seven contradict them. The central one: a hash taken when a file is opened proves nothing unless the file cannot change. So immutability is a precondition of load-time verification, not a second layer, and the host can then run only the release. Plan 02's reason for forbidding hibernation is also wrong: softraid encrypts the hibernation image.
5. **Recommendations for the plan.**
   - Repair the boot test's weak checks first.
   - Add a fitness test to the decision rule.
   - Make tier 1 an agent host, and give staff desktops a plan of their own.
   - Design the update path and each person's own cell before enforcement reaches a staff machine.
   - Let cell packages be added without a reboot.
   - Run agents that vendors build only for other systems in a Linux guest under vmd.
   - Cut the scope to amd64, and test on a machine with hardware virtualization.
6. **Software to pre-install.** A desktop, yes, but it cannot run under today's decisions: packages are valid only inside cells, and a cell cannot show a window. It needs a host class of packages and a revised decision G.
   - **Desktop:** labwc on Wayland after a test on the business's laptops, with Xfce on X11 as the fallback.
   - **Applications:** Firefox ESR, LibreOffice, Thunderbird and KeePassXC.
   - **Agents:** Codex and Crush are packaged for 8.0. Claude Code ships only Linux, macOS and Windows binaries, so "the user's tool of choice" can mean a Linux guest under vmd.
7. **Installation and setup.** Keep OpenBSD's installer (decision AP), but carry our changes as a patch to its source. About nine lines load one file of our own, `pukara.sub`, which holds our defaults, branding and questions; each question can be answered from a response file. Around that:
   - a first-boot setup stage that runs before the securelevel rises;
   - a verification screen that runs the gates;
   - later, signed install profiles for a fleet;
   - and whatever is chosen, verify the sets before the installer touches the disk.

## 1. How the implementation matched the plan

### 1.1 The alpha pass against its own plan
The plan's "done means" (`alpha-pass.md`, Goal) has two parts:
- one command builds nothing, boots the image, runs the checks over the serial console and exits 0;
- a step that could not be done is reported as skipped, with a reason, never as passed.

Run 20261202T182412Z meets it as written.

Exit 0 does not mean that the whole chain held, as the write-up says it does (section 6, item 12):
- `boot-test.py` exits 0 when no step failed, however many were skipped (lines 1176 to 1183).
- When the Secure Boot test disk cannot be made, that step is a skip, not a failure (lines 678 to 680).
- The vexec probe passes whenever the changed copy fails to run, whatever the reason. It prints the kernel's refusal count but never checks it (lines 937 to 946). A refusal for another reason, such as `noexec` (EACCES), would pass.
- The broker's smoke test accepts "NOT confined" (`prototype/broker/smoke.sh`, lines 109 to 110). The snapshot store's smoke test passes when it skips its fifo check.
- `vexec-test.sh` checks an absolute refusal count, and its `mprotect` checks have no positive control. Four of the 37 cell checks would pass under ordinary OpenBSD rules.

On the final run each of these happened as intended: the broker was confined, the refusal count went from 0 to 1, and the fifo check ran. The checks would not catch a regression.

### 1.2 The alpha pass against the project's plan
The order of work (decision AN) asks for each step to work before the next begins. With the maintainer's agreement (`alpha-pass.md`, answer 3), the alpha took a thin slice of all seven at once.

| AN step | How far it got |
|---|---|
| 1. Reproducible rebuild under our keys | The kernel only. Two trees gave the same kernel, for the base kernel and for the prototype kernel. The rest of the release is OpenBSD's own build. |
| 2. Signing tools; the key plan (AA) | A test key signs the release manifest, and the installer refuses a tampered set. No key plan. The signed bytes name neither the algorithm nor the key (AI). |
| 3. Sanitizer kernel, syzkaller, harnesses | Not started; left out at the maintainer's instruction. The pass put four gates in its place. |
| 4. Cells, egress proxy, broker, snapshot store | Prototypes, boot-tested, not joined up. Nothing routes a cell through the proxy, and the broker has workers for 2 of its 10 operations. |
| 5. Load-time verification; signed relinking | Enforce mode works. The list loads late, from the disk it protects, and a failure leaves verification off. No relinking. |
| 6. Verified boot | Secure Boot with test keys refuses an unsigned loader. The loader does not verify the kernel. |
| 7. Installer | Unattended install with our key and our defaults. No setup questions; no key enrolment. |

Decision AO asks for six interfaces to be specified before any code.
- Four have drafts: the cell interface, the load-time verification list, the broker protocol and the signed manifest. They were written about eleven hours after the code: the prototypes were committed at 01:41 to 01:57 on 2026-12-02, the drafts at 12:48 to 12:56.
- The accounting interface and the standing-policy language have none.
- There are no machine-checked models (decision BT).

The alpha plan records this departure.

### 1.3 Departures the alpha plan's table does not record
Every whole decision that the alpha departs from is recorded, in the plan or in the write-up. These smaller departures are not:
- **AG:** one `sshd` exists; the broker-only instance does not.
- **AB:** there is no workspace file system.
- **D8, O, R:** cells share the host's network and terminal, and descriptors can cross into a cell.
- **A6:** the stage's "system path" rule is not implemented.
- **A4:** the mitigation check (S1) and the set-ID check (S2) are much narrower than the suggestions they come from. S1 is not in the boot test and never fails. S2 compares with the release's own list, not a short allowlist.
- **Branding:** the login banner still says OpenBSD.
- **Plan 14:** the `boot>` prompt and the fallback `/bsd.base` start without verification. `/bsd` and `/bsd.base` are neither listed nor flagged immutable.
- **Plans 14 and 15:** OpenBSD's signing keys stay trusted on the installed system (the write-up says so in section 5).
- **W** (a judgement call): the cell launcher, `pukara-kctl`, is written in C.

### 1.4 Statements the evidence does not support
- The write-up's "exits 0 only when the whole chain holds" (section 6, item 12): see 1.1.
- "284 s" for the builder (the plan's status; the write-up's section 2): the logs show 270 s and 415 s.
- "2485 objects identical": it is 2,484 objects and the kernel.
- The write-up (section 3) implies that the four rules first tested only as an ordinary user were all tested again. Only one was. Rules 1, 6 and 7 still have no test that only the kernel can pass.
- The write-up counts 28 commits; there are 32.
- `scripts/alpha/fetch-release.sh` (lines 144 and 145) names `apply-patches.sh`, which does not exist.
- The `Cargo.lock` files lack the "not to be merged" marker that answer 4 asks for.

## 2. How much of each step was done

### 2.1 The alpha's stages

| Stage | Grade | Done | What is missing |
|---|---|---|---|
| A0 Workbench | Met | 90% | The refusal paths of the release fetch are untested |
| A1 Builder guest | Met | 95% | Nothing material |
| A2 Rebuild | Met | 95% | The kernel only; two trees agree, for both kernels |
| A3 Signing | Partly met | 70% | The signed bytes name neither the algorithm nor the key |
| A4 Tests | Partly met | 50% | S1 and S2 narrowed (1.3); the sanitizer and fuzzing left out |
| A5 Cells and services | Met | 80% | "Cannot be dropped" has no kernel test; the cap of 256 is reached but never asserted |
| A6 Load-time verification | Partly met | 65% | Late load from the protected disk; fails open; no system-path rule |
| A7 Verified boot | Met | 95% | Only our RSA-3072 keys are enrolled; the kernel itself is not verified |
| A8 Installer | Met | 90% | No second `sshd` (AG) |
| A9 Write-up | Met | 85% | The errors in 1.4 |

### 2.2 The plans
A commitment counts if it is at least prototyped. Another reader may split commitments differently.

| Plan | Done | The most important gap |
|---|---|---|
| 01 Threat model | 1 of 4 | No record of exceptions on a machine |
| 02 Kernel core | 2 of 5 | Nothing beyond upstream; no sanitizer kernel |
| 03 System calls | 1 of 3 | No check of pledge and unveil coverage |
| 04 Processes and credentials | 2 of 5 | Accounting is one process count |
| 05 libc | 0 of 3 | Inherited mitigations are not checked |
| 06 Toolchain | 3 of 4 | A reproducible kernel only; one architecture |
| 07 File systems | 3 of 5 | No workspace file system |
| 08 Storage crypto | 1 of 4 | A passphrase at every boot; no TPM |
| 09 Networking | 0 of 3 | No work |
| 10 Packet filter | 0 of 3 | Nothing forces a cell through its proxy |
| 11 Wireless | 0 of 3 | Cannot be tested under QEMU |
| 12 Crypto libraries | 1 of 3 | No verifier enforces the accepted algorithms |
| 13 SSH | 1 of 4 | The console is the only way in |
| 14 Boot chain | 3 of 5 | The kernel is not verified at boot |
| 15 Packages and updates | 0 of 4 | No package or update path |
| 16 Drivers | 0 of 4 | No hardware work |
| 17 Architectures | 0 of 2 | amd64 only |
| 18 Virtualization | 0 of 3 | No VM cells |
| 19 Userland base | 1 of 4 | No base cut |
| 20 Authentication | 1 of 3 | Software keys, not FIDO2 |
| 21 Logging and integrity | 3 of 5 | The list loads late and fails open |
| 22 Fuzzing | 0 of 4 | Left out at the maintainer's instruction |
| 23 Build and release | 4 of 6 | No key plan, no real keys, no CI |
| 24 Vulnerability response | 0 of 4 | The 9 userland errata are not applied |
| 25 Documentation | 0 of 2 | No manual pages |
| 26 Agent safeguards | 5 of 7 | The pieces are not joined end to end |
| Licensing | 1 of 4 | Perl's exception is not in the decision list |

### 2.3 The decisions

| Status | Count | Examples |
|---|---|---|
| Implemented | 6 | A, X, Y, AP, AV, D1 |
| Partly implemented | 26 | B, P, S, T, AB, AD, BG |
| Departed from, with a record | 18 | I, J, N, U, Z, AI, AJ, AO, BS |
| Not started | 23 | V, AC, AE, AH, BM, BR, BX |
| Process, legal or naming | 13 | AT, AU, AW, AY |
| Departed from, with no record | 0 | |

### 2.4 Review findings still open in the final code
- The kernel refuses group 0 at cell entry, but other privileged groups, such as `kmem`, `operator` and `auth`, can enter a cell (patch 0101, lines 493 to 508). On OpenBSD `wheel` is group 0, so it is refused.
- `ktrace` and `F_SETOWN` answer EPERM across the boundary where `kill` answers ESRCH, so they show that a process exists.
- `kern.proc` still shows the parent, group and session IDs, and `kern.sysvipc_info` is not filtered.
- A tracer keeps control of a process after it enters a cell.
- The table of dying cells holds 64 and never empties. A race, threads, or an exec into a cell can take a cell past its process cap.
- Files are hashed with the kernel lock held, and a failed batch of hashes stays half-loaded.
- The verification cache is keyed by size and times, which can be fooled.
- The list load fails open (`rc.securelevel`).
- The weak test checks of 1.1.

## 3. What is untenable for the use

The use is the main operating system of a small business: the staff's daily laptops and desktops first, servers later, with AI coding agents running safely on them. One person maintains it, and no money is spent for now (decision AY).

The plans were written for something else: a headless agent server that people manage over SSH from another computer (decisions G and AS; the pre-build audit's "tier 1 is headless servers"). The alpha showed that once load-time verification is enforced, the host can run only the release. Decision BS lets packages run only inside cells, and the only cell defined has no ordinary network. So people's own work and every desktop program have nowhere to run. Nothing installed can be updated. While no money is spent, nothing can be signed for staff machines.

The items, by severity. "New" means that no open choice or earlier finding covers it.

**Blocks daily use**
1. **No desktop, and no plan for one** (G, AS). A video call can run neither on the host nor in a cell. *Recommended:* tier 1 is the agent host; staff keep their present desktops until the desktop has a plan (section 6 sketches one). New.
2. **No update path** (second audit, findings 3 to 5; the write-up's decision 6). At securelevel 2, `syspatch` and `sysupgrade` cannot replace a flagged file, and nothing that a package installs can run on the host. *Recommended:* the update path before enforcement reaches a staff machine. That is finding 5's option 1: updates staged while the system runs and applied in early boot by the verified chain. Until then, the alpha's maintenance boot, with target times for fixes.
3. **People cannot run their own code, builds or tools** (BS, BX; the write-up's decisions 3 and 4). *Recommended:* a development cell for each person, with DNS, outbound access, their own tools, and their own files outside the check.
4. **No signed release can reach staff machines while no money is spent** (AK, AY; findings 6, 30). *Recommended:* an internal release class, built on a machine the business already has. Its root key is kept the way plan 23 keeps the App key, until a token can be bought.
5. **Approvals need two FIDO2 tokens per person, and a second computer** (AJ, Q, AY; finding 23). *Recommended:* interim software approval keys on the computer the person approves from, recorded as a departure under BN.
6. **Laptops: no sleep, no Wi-Fi, an approval for each new device** (AF, D7; findings 12, 20, 38, 39). Plan 02's reason for forbidding hibernation is wrong (section 4.1). *Recommended:*
   - allow hibernation to the encrypted swap;
   - keep suspend to memory off;
   - ship a signed firmware set for tested Wi-Fi chips.
7. **Default-deny outbound traffic for people** (D8, plan 10). *Recommended:* default deny for cells. People's sessions get outbound traffic, with inbound closed. New.

**Costly**

8. **The decision rule never tests "viable" against daily use** ("choose the most secure"). *Recommended:* add a fitness test, then reread AF, BE, BP, BS, BX and D8 under it. New.
9. **One maintainer carries a team's scope** (findings 30 to 34). *Recommended:* cut the scope and record each cut:
   - amd64 only;
   - one route for agent tools;
   - the sanitizer after cells;
   - no relinking until a TPM driver exists.
10. **Every new tool waits for a reboot that stops every agent** (BS). *Recommended:* plan 21's refinement (b). The release manifest lists every file of the curated set, installed or not, so installing needs no reboot. Keep the next-boot rule for code that runs on the host.
11. **Agent tools are two ports, rebuilt and signed by one person** (BM, AH). *Recommended:* agents also run in a Linux guest under vmd, installed as their vendors ship them. Against: decision V's inner cell layer is lost there.
12. **An agent's work leaves only as size-limited exports** (AQ, BL; findings 22, 24, 29). *Recommended:* a pull-request preset on the git host, the way this project's own agents work.
13. **USB sticks and backup disks cannot be written** (H, securelevel 2). A FUSE server writes through the raw device, which securelevel 2 makes read-only. *Recommended:* a narrow kernel rule that allows writes to one approved removable disk. New; the backup-disk case is reasoned from the source, not tried.
14. **No hardware virtualization and no real machines for testing** (findings 34, 41). *Recommended:* a machine the business has, with hardware virtualization, as builder and test host.
15. **The order of work reaches the use last** (AN; finding 34). *Recommended:* enforcement only after the update path and each person's cell exist.
16. **Three architectures at once** (BP; findings 35, 36). *Recommended:* tier 1 is amd64 only until the business runs something else.

**Risky**

17. **The boot chain on the business's own machines** (AD, BE; findings 6, 7, 12, 40). Decision BE drops any machine whose firmware refuses 3072-bit keys, and there is no list of supported machines. *Recommended:* inventory every machine now and run the tests the plans name on each.

**Minor**

18. **A panic stops a machine in the kernel debugger.** `ddb.panic=1` is OpenBSD's default, and no plan mentions ddb. At the console, the debugger also reaches the memory that holds the disk key. *Recommended:* `ddb.panic=0` and `ddb.console=0` on staff machines; ddb stays on debug kernels.
19. **No place for a service that takes connections**, for the later server phase. *Recommended:* a service cell, designed when that phase starts.

## 4. Discoveries the plan did not account for

The agents recorded 85 discoveries; `build/work/reports/audit-discoveries.md` has all of them, with evidence.

### 4.1 Where the plans are wrong
- **Load-time verification.** Plan 21 (line 5) treats a hash check at load as the check. Plans 21 and 07 call immutability and securelevel "a second layer". But a hash taken at open does not bind the pages read later. Immutability is a precondition of the check, and with it the host runs only the release.
- **Hibernation.** Plan 02 forbids hibernation because "a search of the hibernate code found no image encryption". That search missed `sys/dev/softraid.c`: `sr_hibernate_io` encrypts the image with the CRYPTO volume's AES-XTS key before writing it. Suspend to memory keeps the keys in memory and stays a real risk; hibernation does not.
- **"The cell system calls"** (README, Specifications). `pinsyscalls` makes each new system call cost a libc rebuild, so the prototype uses a sysctl node.
- **SSH host keys.** Plan 23 and decision BV assume Ed25519 as shipped. OpenBSD 8.0 generates RSA, ECDSA, Ed25519 and MLDSA44-Ed25519 host keys.
- **Signatures.** Plan 15 has every artifact "signify-signed", while AI wants every signed object to name its algorithm. A signify signature's signed bytes name neither the algorithm nor the key.
- **Snapshots.** Plan 07 says "unchanged data costs nothing"; in fact a full manifest is rewritten for every snapshot.
- **Rust.** The alpha plan expected Rust 1.100 from the packages; 8.0 has 1.98.1.

### 4.2 Not in the plans
**Kernel and exec**
- A verification cache keyed by size and times can be fooled. Hashing a file of up to 1 GiB runs under the kernel lock, without yielding.
- An unlisted `ld.so` kills the process after exec's point of no return. Refused mappings are logged as "mmap of ?".
- The `mprotect` rule can break programs, and report mode does not warn about it.
- No plan says who loads the list, when, or what a failure does. The alpha loads it late and fails open.
- A pledged process that reads the sysctl node is killed.
- Every path that names a process crosses the cell boundary, so the cells need an inventory of those paths.
- Root in a cell has to be refused by user, group and supplementary group, after exec is single-threaded.
- Cell numbers are chosen by the caller. The table of killed cells holds 64 and never shrinks, so tests need fresh numbers.
- Refusals leave no lasting record.
- `noexec` refuses with EACCES before verification is asked. Tests that expect the kernel's own refusal must run from a file system that allows execution.

**Installer, image and boot**
- The installer partitions and formats the target disk before it verifies the sets, so a refused install has already wiped the disk (against plan 14's "before writing").
- OpenBSD's install media carry no `SHA256.sig`, and the install ramdisk is 92% full.
- The installer adds `wxallowed` to whichever file system holds `/usr/local` (`install.sub`, lines 3312 to 3315). It relinks at the end of an install and logs its answers. A failing `install.site` stops it. A one-CPU install gets no `bsd.mp`.
- Some defaults came to light only by running the installer: 9600 baud, sets from `cd0`, the fdisk question asked twice, a fully qualified host name, and a missing `INSTALL.amd64`.
- `installboot` puts back the unsigned `BOOTIA32.EFI`, and `sbsign` leaves 512 bytes outside the signature.
- On a stock system:
  - `syspatch -c` is queued at first boot;
  - OpenBSD's keys stay trusted;
  - smtpd listens on loopback;
  - sndiod runs;
  - `library_aslr` relinks at boot.
- One key and one line format sign both the manifest and the verification list, so each verifies as the other. Signed objects carry no purpose and no release number.
- EFI variables cannot be written once the securelevel is above 0 (`sys/dev/efi/efi.c`), so key enrolment has to happen before it rises.

**Build and reproducibility**
- Directories change the kernel through `__FILE__` strings and RETGUARD cookie names. The plans name only `newvers.sh` and link order.
- `make` ignores changed flags, so an incremental build differs from a clean one. The prototype kernel was `008a2ba6…` built incrementally and `5b1a5000…` built clean.
- Our own tools were not repeatable at first: the signing time, the compressor's bytes, the Git state and the ramdisk output.
- The first release tooling missed 282 hard links, 11 of the 43 set-ID files among them, and the `etc.tgz` nested in `base80.tgz`.
- Rust's package closure pulls in curl and the HTTP/2 and HTTP/3 libraries. Base itself has 10 mitigation findings (non-PIE programs).

**Testing method**
- Negative checks need positive controls.
- A test run as an ordinary user passes for the wrong reason, because OpenBSD refuses that user anyway.
- A refusal must be checked by its outcome, not by a tool's exit status.
- Test on the image's own layout.
- Gates check the plans' values, not upstream's defaults.
- A stand-in release, one kernel under two names, passed `kernel-identity`.
- Agents' briefs and reports were wrong more than once. Decision AZ covers only reviewers' findings.
- The console log helper logged passwords, until it was fixed.

**Agent services**
- A script worker's content hash does not cover `sh` or the tools on `PATH` (BI).
- The journal (BG):
  - a torn last line makes it unopenable;
  - its format number is never read;
  - every refusal costs a synced write;
  - it has no rotation.
- A timeout kills only the direct child, and worker output is unreviewed (BJ).
- The egress proxy:
  - it straddles two routing domains;
  - numeric host names such as `127.1` need normalising;
  - it must resolve only after the list check;
  - removing a list line does not cut open tunnels;
  - its log has no size limit.
- Snapshots:
  - a swapped symlink can lead a snapshot walk out of the workspace, and a fifo hangs the walker;
  - a cell can make its own snapshots fail;
  - a restore brings back protected files.

**Tools and environment**
- QEMU's threaded TCG aborted five times.
- The work environment has no hardware virtualization, and fixed waits fail under host load.
- The builder relinks at every boot, which slows each job.

### 4.3 OpenBSD's own code
Some discoveries concern OpenBSD's own code. Under decision AR they are not described here; a person will verify them privately. Most of those listed in the review reports look like documented or POSIX behaviour. They matter only as paths the cell boundary has to cover.

## 5. Recommendations for the plan

Each is written as a decision to put, options recommended first.

**R1. Repair the gate before anything else.** **Decided on 2026-12-08: option 1 (BY).** The boot test is the project's only proof of the whole chain (the write-up's feature 12).
1. **Make every check mean what it says (recommended):**
   - exit non-zero when a step is skipped, except in an explicit partial run;
   - make a test disk that cannot be built a failure;
   - require the kernel's EPERM and a rising refusal count in the vexec probe;
   - require "confined" on OpenBSD;
   - give every negative check a positive control.

   For: the gate proves what it claims. Against: some hours of work, and the image built again.
2. **Leave the checks, and read the details log after every run.** For: no work. Against: a regression passes in silence.

**R2. A fitness test in the decision rule.** **Decided on 2026-12-08: option 1, in the tighter wording the trial wrote (BZ).** Today: "when two or more options are viable, choose the most secure".
1. **An option is viable only if a person can do their daily work with it on the business's own machines, and one maintainer can keep it up (recommended).** AF, BE, BP, BS, BX and D8 are then read again. For: decisions fit the use. Against: some choices become less strict.
2. **Keep the rule, and record exceptions under BN one by one.** For: the rule is unchanged. Against: exceptions become the norm.

**R3. Two machine roles.** **Decided on 2026-12-08: option 1 (CA).**
1. **Tier 1 is the agent host, headless as now. A staff desktop role gets its own plan, which starts when the update path and the person's own cell work (recommended).** For: the first useful machine comes sooner, and the desktop is designed rather than added on. Against: staff keep their present systems for a while.
2. **The desktop in tier 1 now.** For: one system for everything. Against: the desktop's whole package set has to be listed, signed and updated before anything ships.

**R4. The update path before enforcement on a staff machine** (findings 3 to 5). **Decided on 2026-12-08: option 1 (CB).**
1. **Updates staged while the system runs, and applied in early boot by the verified chain before the securelevel rises (recommended).** For: it works with flagged files and securelevel 2. Against: a reboot for each update.
2. **Two system partitions.** For: a failed update falls back. Against: the inactive partition has to be written at securelevel 2, which raw-disk protection forbids.
3. **Flags on a subset only.** For: fewer reboots. Against: a running root can replace files.

**R5. Each person's own cell**, with decision AB's workspace file system. **Decided on 2026-12-08: option 1 (CC).**
1. **A development cell for each person, beside the agents' cells (recommended).** It has DNS and outbound access, the person's tools from packages valid in cells, and their own files outside the check. For: people work as on any Unix machine, and the host still runs only the release. Against: a second kind of cell, with a wider policy.
2. **Unlisted code on the host after an approval** (the write-up's decision 3). For: no new kind of cell. Against: the immutability rule no longer holds on the host.

**R6. Cell packages without a reboot** (BS). **Decided on 2026-12-08: option 2, against the recommendation here (CD).** In the trial of option 1, root at securelevel 2 installed and ran python and node with no approval and no reboot.
1. **Plan 21's refinement (b) (recommended).** The release manifest lists every file of the curated set, installed or not. For: adding a tool needs no reboot. Against: what may run is everything signed for the release, and the manifest grows.
2. **Keep BS.** For: what may run never grows on a running system. Against: each new tool stops every agent.

**R7. Agents as their vendors ship them** (BM, V). **Decided on 2026-12-08: option 2, against the recommendation here (CE).** The Linux guest could not be run on the build host, and a guest has none of the cell's rules.
1. **Codex and Crush as signed packages valid in cells; any other agent in a Linux guest under vmd, installed as its vendor ships it (recommended).** Crush waits for its licence question to be answered. For: the business's agent of choice works, Claude Code included. Against: a guest lacks the inner cell layer (V), and it needs memory.
2. **Packaged agents only.** For: everything that runs is signed. Against: it excludes the tools people actually use.

**R8. Laptops and removable disks** (AF, D7, H). **Decided on 2026-12-08: option 2 for now, against the recommendation here (CF).** Option 1's hibernation failed one confidentiality test after resume.
1. **Recommended:**
   - hibernation to the encrypted swap allowed;
   - suspend to memory off;
   - a signed firmware set for tested Wi-Fi chips;
   - one approved removable disk writable at securelevel 2.

   For: a laptop becomes a daily machine. Against: a narrow kernel change for the disk rule.
2. **Keep AF and H as written.** Against: laptops cannot be used as daily machines.

**R9. A scope one maintainer can carry** (BP, AN, U). **Decided on 2026-12-08: option 1 (CG).**
1. **Recommended:**
   - amd64 only in tier 1;
   - the sanitizer kernel and syzkaller before any prototype is promoted, rather than before it is written;
   - no relinking until a TPM driver exists;
   - a machine the business has, with hardware virtualization, as builder and test host.

   For: the work fits one person. Against: arm64 and riscv64 wait.
2. **Keep the scope.** Against: nothing reaches the business's machines for a long time.

**R10. Working within decision AY.** **Decided on 2026-12-08: option 1, with conditions (CH).**
1. **Interim software approval keys and an internal release class, each recorded under BN with an end date (recommended).** For: staff machines can be used before tokens are bought. Against: weaker keys for a while.
2. **Nothing on staff machines until tokens can be bought.** Against: no use until then.

**R11. Security work the alpha found, before any prototype is promoted:** **Decided on 2026-12-08, item by item:** privileged groups (CI), the cache (CJ), hashing without the lock (CK), the debugger (CL), fail closed (CM), `wxallowed` (CN), the record of refusals (CO), the kernel files (CP), and the loader, by a signed list of kernels (CQ). Separating signed objects by purpose and release was decided the same day (CW). The cell-boundary inventory was not tried.
- list and flag `/bsd` and `/bsd.base`, and have the loader verify the kernel;
- separate signed objects by purpose and release, so a list cannot pass as a manifest;
- key the verification cache by something that cannot be forged, and hash without the kernel lock;
- complete the cell-boundary inventory, and refuse privileged groups other than 0;
- load the list early and fail closed;
- keep a lasting record of refusals;
- keep `wxallowed` off every file system the host runs from;
- set `ddb.panic=0`.

**R12. Process.** **Decided on 2026-12-08: adopted (CR).**
- Specifications before code from now on.
- A TLA+ model of the cell rules, taken from the prototype as it stands (BT).
- A review by an agent that took no part before a prototype is promoted (AZ).
- The boot test stays the gate for every change.

## 6. Software to pre-install

### 6.1 The constraint
With load-time verification enforced, the host runs only files in the release's signed list. Decision BS makes package entries valid only inside a cell, and a cell has no display. So under today's decisions, a desktop, a browser or an office suite installed as packages could not run anywhere a person can see it. Pre-installing them needs two things:
- a host class of packages, listed in the release manifest;
- a revised decision G.

### 6.2 Layers

| Layer | What | Why |
|---|---|---|
| Base (decision C) | Unchanged: kernel, libc, crypto, ssh, pf and the core tools. X stays in OpenBSD's optional sets. | A small audited base |
| Default signed set, agent host (now) | Codex and Crush, with git, ripgrep, jq, Python, Go, Rust and Node, all valid in cells | Decision BM's agents and what they need |
| Default signed set, staff desktop (host class) | labwc on Wayland, with foot, fuzzel and swaylock; Firefox ESR; zathura with mupdf for PDF; KeePassXC; wireguard-tools | All packaged for 8.0; Firefox ESR needs no W^X exemption |
| Optional profiles, chosen at install | Office: LibreOffice with macros off, Thunderbird. Chromium. Printing and scanning (cups, sane). Xfce on X11 as a fallback desktop. Local models (llama.cpp, whisper.cpp), valid in cells only | Roles differ |
| The person's own choice | Compilers, runtimes and editors in their own cell. Any other agent in a cell, or in a Linux guest under vmd when it has no OpenBSD build | Nothing a person adds runs on the host |

### 6.3 The desktop
Decided on 2026-12-08: labwc, with untrusted programs confined (CX). It is not fit as configured: see [plan 27](27-staff-desktop.md).
- **Wayland with labwc (recommended).** For: clients cannot read each other's input or screens, which an agent's window must not be able to do (plans 19 and 26). It is a stacking desktop staff can use without training. Against: Wayland on OpenBSD is young. VT switching is reported missing from seatd (not verified here), and decision Q's reserved approval screen needs it. Test it on the business's laptops first.
- **X11 with Xfce.** For: the most mature desktop on OpenBSD, and VT switching works. Against: any X client can read every other client's keystrokes and screen, so an agent with a window could watch the person.
- **GNOME 49 or KDE Plasma 6.7.** Both are packaged. Against: they are large, and their D-Bus and polkit services overlap the broker.

The agent has no window of its own. It is a terminal program in its cell, and the person attaches to it from a terminal. Approvals belong on decision Q's reserved console screen, which only the broker owns.

### 6.4 Agent tooling
Decided on 2026-12-08 with R7: packaged agents only (CE). In the trial Codex ran from a file system without `wxallowed`, so the second point below did not hold for that version.
- **Codex and Crush.** Codex 0.157.0 (Apache 2.0) and Crush 0.96.1 (FSL-1.1-MIT) are in OpenBSD 8.0's signed package list.
- **Codex needs `wxallowed`.** Codex and Node are marked `WXNEEDED` in their binaries. They run only from a file system mounted `wxallowed`, and the code they generate at run time is outside load-time verification. Crush, a Go binary, needs no exemption. A cell that runs Codex needs a `wxallowed` workspace, which decision R should name. The image already mounts `/usr/local` `wxallowed`, the installer's default.
- **Crush's licence** bars a "Competing Use": making it available in a commercial product that replaces it. Each version becomes MIT after two years. Shipping it waits on that licence question (BM, `licensing.md`).
- **Claude Code** is proprietary. Its npm package (2.1.335) installs a native binary, with builds only for Linux (glibc and musl), macOS and Windows, and OpenBSD has no Linux emulation. So it runs only in a Linux guest under vmd. Its subscription login keeps a token inside the guest, which breaks plan 26's "secrets never inside". An API key that the egress proxy substitutes keeps the rule.
- **Other agents.** Aider (Python) and Goose (Rust) may run in a cell, but neither is packaged and neither is supported. opencode needs Bun, which OpenBSD does not have.
- **Egress.** Each agent needs its provider's API host allowed by the egress proxy. Record each tool's hosts first, by running it with the proxy in log-only mode.

### 6.5 Business basics
- **Browser:** Firefox ESR. Firefox and Chromium are confined with pledge and unveil on OpenBSD.
- **Calls** run in the browser, since there is no native Zoom, Teams or Slack client. Test cameras and audio on the business's laptops. OpenBSD has no Bluetooth, so headsets must be wired or USB.
- **Mail:** Thunderbird.
- **Office:** LibreOffice.
- **Passwords:** KeePassXC.
- **VPN:** `wg(4)` in base, with wireguard-tools.

### 6.6 Local models
Offer llama.cpp and whisper.cpp as an optional set valid in cells, and amend AS to "remote models by default". For: confidential code need not leave the machine, and people get dictation. Against: inference on a laptop's processor is slow, and model weights are untrusted downloads.

### 6.7 Decisions to revise
Status on 2026-12-10: every item below is settled by a later decision; [plan 27](27-staff-desktop.md) says which.
- **G:** a start condition for the desktop, and graphics drivers in the default kernel for the supported machines.
- **BS:** a host class of packages.
- **AH:** allow re-listing OpenBSD's own binary packages for the desktop class, since one person cannot rebuild browsers.
- **AS:** remote models by default. (Settled for tier 1 by CA; local models on the desktop stay open in plan 27.)
- **Q:** the reserved console as the desktop's approval screen.
- **R:** name the `wxallowed` workspace.
- **BM:** Crush after its licence question is answered; vendor agents in a guest.
- **C and the licensing list:** a licence class for packages in the release but not in base.

The kernel's list holds at most 65,536 lines; a desktop set must fit in it.

## 7. Installation and setup

### 7.1 Today
- **The installer.** OpenBSD's text installer runs from OpenBSD's install ramdisk. Only two things in it are changed: the key, and its refusal to install unverified sets.
- **The answers.** A response file answers every question. The alpha needed workarounds:
  - the GPT question answered twice;
  - the console speed;
  - where the sets are;
  - `+site*` to pick the site set;
  - "INSTALL.amd64 not found".
- **Hardening.** Our site set's `install.site` hardens the new system afterwards: immutable flags, `noexec` on three mounts, and no `rc.firsttime`.

### 7.2 Our customizations on the setup screens
Decided on 2026-12-08 (CS): not the hook recommended here, but the first-boot stage of 7.3, with the installer changed only to verify the sets before the disk is written (7.4, first point). The hook was built and ran; it costs a 12-hunk patch and six replaced installer functions.
The recommended mechanism:
- **One hook in OpenBSD's installer.** One file of our own, `pukara.sub`, goes into the install ramdisk.
  - `install.sub` reads it once its own functions are defined (after line 3691). Nothing has been asked by then, so it serves interactive and unattended installs alike.
  - One call, `pkr_questions`, goes after the root disk is chosen and before anything is written to it (between lines 3226 and 3228).
- **Our defaults, in `pukara.sub`:**
  - our release key;
  - our kernels and the site set selected by default, so no `+site*` answer is needed;
  - no xenodm question;
  - no calls to openbsd.org;
  - our disk layout, with the workspace file system (AB);
  - no upgrades until the update path exists.
- **New questions.** Each has a response-file answer and a safe default.
  - The FIDO2 public keys for approvals, up to two (AJ).
  - The keys for administration over SSH (AG).
  - Whether departing from a default needs an approval (BN), with the explanation plan 01 asks for.

  The approval path (Q) is shown rather than asked, until paths 2 and 3 exist.
- **Two upstream defaults, changed in place:** `sshd` off (line 2245, now "yes") and disk encryption on (line 3133, now "no").
- **The answers reach the new system** through the installer's own copy of `/tmp/i/*.conf` into `/mnt/etc` (lines 3392 to 3394). `install.site` then checks them and writes the `sshd` and broker configuration.
- **Branding.**
  - The welcome in `dot.profile` and the closing message (line 3066) change in shell.
  - The boot menu's "OpenBSD", the `\EFI\OPENBSD` directory and the loader's banner need small C patches.
  - The first kernel line, the partition types and `uname -s` must keep saying OpenBSD, because the installer and other tools read them.
- **Size.** About nine lines change in OpenBSD's files. They are kept as a patch in `patches/` against `distrib/miniroot` and applied without fuzz. Once the builder can build the whole system, the ramdisk is built from the patched source. Until then, the same patch and `pukara.sub` go into the ramdisk's copy, as the alpha's edits do today, but from files under review rather than inline edits. That keeps decision AP's "change only what is required" honest, and each OpenBSD release becomes a small merge.

### 7.3 Complements
- **A verification screen.** The last step of `install.site` runs the four gates and the boot test's checks, and stops the install on a failure. They run once more at first boot.
- **A first-boot setup stage, run once from `/etc/rc.securelevel` before it raises the securelevel.**
  - After that point nothing can write EFI variables (`sys/dev/efi/efi.c`), make a file system or change the pf rules.
  - It runs without input by default, and an immutable marker locks it afterwards.
  - It proves the approval keys with a challenge signed by `ssh-keygen -Y sign`. The broker's own verifier checks the challenge, because `-Y verify` ignores the PIN and touch flags.
  - Plain text first; a graphical setup belongs to the desktop role.
- **Secure Boot enrolment (AD), in that stage.** It runs only when the firmware is in Setup Mode, and is off by default. Test keys go only on test machines until a signing token can be bought (BD, AY).
- **A fleet.**
  - For now, response files only on media the maintainer keeps, with a hashed root password and a one-time disk passphrase changed at first boot (`bioctl -P`).
  - OpenBSD's autoinstall fetches its response file over plain HTTP and checks no signature. Signed install profiles wait until the key plan names a provisioning key.

### 7.4 Fix whatever is chosen
- **Verify the sets before touching the target disk.**
- **Remove OpenBSD as a trust anchor:**
  - its keys in `/etc/signify`;
  - `installurl`;
  - `fw_update` during the install;
  - the installer's calls to openbsd.org.
- **Stop the installer adding `wxallowed`.** It lands on `/usr`, or on `/`, when `/usr/local` is not separate. Plan 26 says never on the host.
- **Ship an `INSTALL.amd64`.**
- **Remove the `BOOTIA32.EFI` that `installboot` puts back.**
- **Fix the closing message**, which promises mail that is never sent.
- **Write `noexec` in the installer's own fstab step**, instead of patching it afterwards.

### 7.5 Decisions to revise
Status on 2026-12-10: every item below is settled by a later decision; [plan 19](19-userland-base.md) says which.
- **AP and plan 19:** allow one sourced file and about ten one-line changes, branding included.
- **Plan 19's first boot:**
  - public keys at install, proved at first boot;
  - one stage that runs before the securelevel rises, shared with recovery and updates (findings 4 and 5).
- **BN and BU:** choices made during the install cannot be approved, since no key exists yet. Record and show them, and apply BU from first boot.
- **Q:** paths 2 and 3 cannot be offered until they exist (finding 23).
- **AB:** our layout template in both install modes, mounted `nodev,nosuid,userquota`, without `wxallowed`.
- **AJ and AA:** decide attestation before the setup code is written.
- **AD, with finding 7:** where enrolment happens, and the key hierarchy.
- **BM:** agents are installed after first boot, since no approval path exists during the install.
- **D8:** `pf.conf` ships in the site set; no setup question.
- **Findings 5, 12 and 37:** refuse upgrades; no `fw_update` during the install; the install kernel's flags.

## 8. Method and checks

Six agents audited one question each:
- the alpha against its plan;
- the coverage of the plans;
- the fitness for the use;
- the discoveries;
- the software;
- the installer.

None had taken part in the work, and each worked read-only. The orchestrating agent then checked the following:
- **Coverage.**
  - Only two broker workers exist, both shell scripts, for ten operations.
  - The specifications' commit times.
  - The broker accepts `memory-mb` and `cpu-percent`, with no kernel cap behind them.
  - The sysctl gate's `ddb.panic=1` is "as shipped by OpenBSD; listed so that a change is seen".
- **The alpha against its plan.** The boot test's exit status, the skip on a failed test disk, the vexec probe and the broker's smoke check are as described, at the cited lines. The final run's details show that the broker was confined and that the fifo check ran. Corrected: `wheel` is group 0 on OpenBSD and is refused; the privileged groups that still enter are others.
- **Software.**
  - The signed package list for 8.0 amd64 has 13,060 entries.
  - The Codex, Crush, Node and Firefox ESR packages were downloaded and their hashes matched against that list. Codex and Node carry `WXNEEDED`; Crush and Firefox ESR do not.
  - Claude Code's npm metadata: version 2.1.335, native builds for Linux, macOS and Windows only.
  - The image mounts `/usr/local` `wxallowed`.
- **Fitness.** The hibernation claim holds: `sr_hibernate_io` in `sys/dev/softraid.c` encrypts with AES-XTS.
- **Discoveries.** The MLDSA44-Ed25519 host key appears in the image's console logs. The observations about OpenBSD's own code were sorted, and two were added to the private list for a person to verify.
- **Installer.** The `install.sub` lines 2245, 3066, 3133, 3312 to 3315 and 3392 to 3393, and the securelevel test in `sys/dev/efi/efi.c`.

Not verified here:
- VT switching under Wayland on OpenBSD;
- whether Aider and Goose run on OpenBSD;
- each agent's egress hosts;
- the backup-disk case at securelevel 2.

Nothing was tried on real hardware or under hardware virtualization.
