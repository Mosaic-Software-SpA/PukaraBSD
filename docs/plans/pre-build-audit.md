# Pre-build audit

Audit of the plans and repository on 2026-11-30, before any code is imported.
Facts were checked against the local `openbsd-src/` clone at
[`5da2b32c6c`](https://github.com/openbsd/src/tree/5da2b32c6c831b22e0ebcca32dd58184789e4fc9)
and against [`openbsd/ports` at `39d8a555f4`](https://github.com/openbsd/ports/tree/39d8a555f44cc9959b3506c90968442527eff3cb).
Each finding lists options with the security-first recommendation first.
Nothing here is decided until it appears in the [decision table](README.md).

**Outcome (2026-11-30):** the first option was chosen for every finding in sections A and B, except A1, where the QEMU guest (option 2) was chosen for now with dedicated hardware required before the first signed release. They are decisions X to AH. The first option was also chosen for C1 to C6 and C8, and the second (rename now) for C7; they are decisions AN to AU.

## A. Prerequisites for starting

### A1. There is nowhere to build
OpenBSD builds only on OpenBSD. `Makefile.cross` cross-builds between OpenBSD
architectures from an OpenBSD host; it is not a Linux cross-build. The project
has no build machine and no CI.
1. **Dedicated physical amd64 machine running OpenBSD (recommended).** For:
   release builds and keys never share a host with other work; it is also the
   only way to test vmm, the TPM, the IOMMU and the real boot chain. Against:
   hardware to buy and keep.
2. **OpenBSD guest under QEMU/KVM on an existing Linux machine.** For: available
   today, enough for the first milestone. Against: the builder shares a host
   with unrelated software; vmm inside it needs nested virtualization; no TPM
   or IOMMU testing.
3. **Cloud instance.** For: cheap and disposable. Against: release builds on
   someone else's infrastructure; same hardware-testing gaps.

### A2. The repository has no licence for its own content
There is `NOTICE` and an empty `LICENSES/`, but no licence for the documents or
for code we will write. Published as is, it would be all rights reserved.
1. **ISC for our code and documents, with a Developer Certificate of Origin
   sign-off on commits (recommended).** For: OpenBSD's own preferred licence, on
   the permitted list, shortest text to audit; sign-off records provenance
   without a contributor agreement. Against: no patent grant.
2. **BSD-2-Clause.** For: equally permitted and widely understood. Against:
   nothing material; slightly longer.
3. **MIT or Apache-2.0 dual licence for the Rust components.** For: the Rust
   ecosystem's convention, with a patent grant. Against: Apache-2.0 is not on
   the permitted base list; two licences in one base.

### A3. No rules for how the system itself gets written
The threat model assumes agents may be malicious, and the project is being
planned with agents. Plan 23 asks for two-person review but nothing says who
may change what.
1. **Human review and signed commits for the trusted computing base; agents
   never push to the main branch (recommended).** Kernel, boot chain, broker,
   proxy, crypto and release tooling need review by a person who did not direct
   the change. For: matches the threat model; bounded cost. Against: needs a
   second qualified person or an outside reviewer.
2. **Human review of every change.** For: strongest. Against: slowest; review
   quality drops when everything is reviewed.
3. **Agent review with human spot checks.** For: fastest. Against: contradicts
   the project's own assumption about agents.

### A4. No key-management plan
Plans say "offline keys" and "hardware key" without covering rotation,
revocation, compromise or loss. Three kinds of key are involved: release
signing keys, the human's approval keys (decision Q), and per-machine TPM keys
(decision U).
1. **Write the key plan before the first signed build (recommended):** an
   offline root that signs short-lived release keys; a documented revocation
   and compromise procedure; at least two approval keys enrolled at setup, with
   recovery only from the physical console in single-user mode; a re-enrolment
   path when a mainboard is replaced. For: no key event is improvised. Against:
   process work before any code.
2. **Recovery codes for approval keys.** For: convenient. Against: a code
   stored on the machine is readable by whatever compromises it.
3. **Remote reset by an administrator.** For: suits fleets. Against: a new
   remote path to the most sensitive setting.

## B. Plans that conflict with each other or with the source

### B1. Securelevel 2 forbids creating workspace filesystems
Plan 02 sets securelevel 2 after boot. At that level "raw disk devices are
always read-only whether mounted or not" (`securelevel(7)`), so no filesystem
can be created after boot. Decision R puts each workspace on a dedicated mount.
1. **One workspace filesystem made at install; each cell gets a directory and a
   per-user disk quota (recommended).** UFS quotas are in the default kernel.
   For: keeps securelevel 2; the mount flags in decision R still apply to the
   whole filesystem. Against: cells share one filesystem, so the quota and the
   permissions are the separation.
2. **Securelevel 1, OpenBSD's default.** For: filesystems can be created on
   demand. Against: root can write raw disks, which defeats file flags.
3. **VM disk images for every cell.** For: images are files, unaffected.
   Against: amd64 only.

### B2. The amd64 IOMMU driver ships disabled
Plans 16 and 17 make an IOMMU mandatory. OpenBSD's `acpidmar` was added in 2020
"(disabled)" and is still `disable` in `GENERIC`; the arm64 `smmu` is enabled.
1. **Enable and validate it on the supported-hardware list as a tier-1 gate,
   after finding out why upstream keeps it off (recommended).** For: meets the
   threat model's hostile-device adversary. Against: unknown amount of work.
2. **Until then, amd64 tier 1 is limited to machines with no external DMA
   ports, or to VM guests.** For: honest and immediate. Against: narrows
   hardware.
3. **Ship without it and treat DMA devices as trusted.** For: no work.
   Against: contradicts the threat model.

### B3. There is no verified boot to build on
Plan 14 requires a signed, verified boot chain. The OpenBSD bootloader verifies
nothing and has no UEFI Secure Boot support.
1. **Our own Secure Boot keys, enrolled in firmware (recommended).** For: no
   third party in the trust chain. Against: an enrolment step per machine; some
   cloud providers do not allow custom keys.
2. **A shim signed by Microsoft's UEFI authority.** For: boots on stock
   firmware. Against: trusts that authority; an external review process for
   every shim release.
3. **No Secure Boot; TPM measurement and sealing only.** For: least work.
   Against: detects tampering, does not prevent it.

### B4. vmd cannot share a directory with a guest
Decision V wraps each cell in a VM on amd64. `vmd` has block, network and SCSI
devices only; there is no shared filesystem.
1. **The workspace lives inside the VM's disk image; results leave as explicit,
   reviewed exports through the broker (recommended).** For: no new device
   model; the host never parses guest file requests. Against: the human cannot
   browse the workspace directly.
2. **Add a virtio filesystem device to vmd.** For: convenient. Against: a new
   host-side parser of hostile guest input.
3. **NFS between guest and host.** For: existing code. Against: NFS is off by
   default for good reason and is unauthenticated.

### B5. Storage and suspend items that are new code, not configuration
Plan 08 and plan 02 list FIDO2 disk unlock, an Argon2-class KDF, TPM sealing,
key wipe on suspend and an encrypted hibernate image. In the source: softraid
uses `bcrypt_pbkdf`; the bootloader has no FIDO support; the TPM driver only
saves state before suspend; a search of the hibernate code found no encryption.
1. **Tier 1 uses passphrase full-disk encryption as OpenBSD ships it, adds TPM
   sealing when the driver exists, and disables suspend and hibernate
   (recommended).** For: no half-built key handling; tier 1 is headless
   servers. Against: no suspend or hibernate.
2. **Build all of it for tier 1.** For: the plan as written. Against: boot-time
   crypto and USB code in the bootloader, before the basics exist.

### B6. `sshd` off by default against approval over SSH
Plan 13 keeps sshd off. Decision Q's default approval path is an SSH endpoint,
and a headless machine is administered over SSH.
1. **Two separate instances, both off until setup: an administration sshd and a
   broker-only approval endpoint, each hardware-key only (recommended).** Setup
   on a console enables what is chosen; a headless image enables key-only
   administration from provisioning data. For: nothing listens by default; the
   approval endpoint never grants a shell. Against: two configurations to
   maintain.
2. **One sshd with a forced-command key for approvals.** For: simpler.
   Against: a single daemon and key store for both shell access and approvals.

### B7. Agent tools come from ports, a second upstream
Base contains no agent tools, nor Rust, Node, Python or git. OpenBSD ports has
8,658 ports, including `lang/rust`, `lang/node`, `lang/deno`, `lang/go`,
`lang/python`, `devel/git`, `textproc/ripgrep`, and two coding agents:
[`devel/codex`](https://github.com/openbsd/ports/blob/39d8a555f44cc9959b3506c90968442527eff3cb/devel/codex/Makefile)
and `devel/crush`. Claude Code, OpenCode and Gemini CLI are not there.
Decision W also makes a port (Rust) a build dependency of base.
1. **A small curated package set that we build and sign: the toolchains, git,
   and the agents we support (recommended).** For: every installed tool is one
   we built from pinned source. Against: we track and patch that subset
   ourselves, and porting an agent that has no OpenBSD support is real work.
2. **Track the whole ports tree.** For: breadth. Against: a second upstream
   larger than base.
3. **Leave tool installation to users.** For: no work. Against: unsigned,
   self-updating tools inside cells, which decision R forbids.

## C. Missing pieces

Options were added on 2026-11-30, the security-first one listed first. None is
decided until it appears in the [decision table](README.md).

### C1. Order of work
No milestones exist beyond "rebuild an unmodified release" (decision N). The
kernel build embeds user, host and date (`sys/conf/newvers.sh`), so even that
first milestone needs patches.
1. **Foundations first (recommended).** In order: a reproducible rebuild of an
   unmodified release; signing and release tooling with the hybrid signatures
   (AI); a debug kernel with the sanitizer and syzkaller (I, J); the cell label
   and its accounting (S, T), then the proxy, broker and snapshot daemon;
   load-time verification (K); verified boot (AD, AK, U); the installer. For:
   every kernel change is written under the best bug detector and ships
   through a signed, reproducible pipeline. Against: nothing an agent can use
   for a long time.
2. **Userland agent services first, on unmodified OpenBSD,** with the build
   pipeline in parallel. For: early experience with the policy, the approval
   flow and the proxy; no kernel risk; in line with decision E. Against:
   without the cell label the isolation is user IDs, chroot and routing
   domains only, good for testing the design and not for running untrusted
   agents; two fronts at once.
3. **Verified boot first.** For: the root of trust exists before anything is
   built on it. Against: it depends on a TPM driver and a signing token that
   do not exist yet; the most unknowns; nothing yet to protect.

### C2. Specifications
Six interfaces have no definition: the cell system calls, the accounting
interface, the load-time verification list, the broker protocol, the
standing-policy language and the signed manifest format. Each is a kernel or
wire interface that is expensive to change later.
1. **A written specification before code for each, plus a machine-checked
   model of the two that decide security: the cell-label rules and the
   approval protocol (recommended).** For: reviewers (decision Z) have
   something independent to check agent-written code against; model checking
   finds design holes before code exists. Against: the slowest start; needs
   modelling skill; a model can drift from the code.
2. **A written specification before code, prose only.** For: reviewable and
   cheaper. Against: prose misses interleavings and corner cases.
3. **Prototype first, specify before merging to main.** For: the specification
   is informed by something that runs. Against: prototypes become the product,
   and kernel interface mistakes get baked in.
4. **Code and manual pages are the specification,** as in OpenBSD itself. For:
   least overhead. Against: nothing independent to review against.

### C3. Installer and first boot
OpenBSD's installer is a 3,752-line shell script
(`distrib/miniroot/install.sub`). It already asks whether to encrypt the root
disk and supports unattended installs from a response file.
1. **Keep OpenBSD's installer and change only what the decisions require
   (recommended):** encryption on by default (AF), our install sets (M), sets
   verified with the hybrid signatures (AI), nothing listening afterwards
   (AG), then a first-boot step on the console that enrols the FIDO2 keys (AJ)
   and chooses the approval path (Q). For: the least new code running as root
   before any protection exists; stays mergeable with upstream. Against: a
   shell script that parses answers as root; a plain interface.
2. **A new installer in Rust.** For: memory-safe and testable. Against: a
   large new root-privileged program that only we maintain.
3. **No interactive installer: prebuilt signed disk images plus first-boot
   provisioning.** For: the smallest install-time code; identical machines.
   Against: the disk encryption key has to be created at first boot; it is a
   form of image distribution, which is deferred until go-live (decision N).

### C4. How a person uses an agent's work
Decision R says the human does not execute workspace content from their own
session, decision AE that results leave a VM cell as reviewed exports, and
tier 1 has no graphics (G). Nothing yet says how review, export or running
actually happen.
1. **Reviewed export through the broker (recommended).** Work leaves a cell
   only as a patch series or a git bundle. The human reads the diff in a
   viewer that shows control characters inert, then applies it to their own
   repository. Running and testing happen in another cell. The human can
   attach to a cell's terminal to work beside the agent. For: the human's
   session handles a sanitized diff and never opens the agent's repository,
   whose configuration and hooks can run commands; every export is in the
   audit log. Against: friction; large changes are hard to review as diffs;
   the viewer and the export tool are new code.
2. **Push from the cell to a git host and review there as a pull request,**
   with a branch-scoped credential injected by the proxy. For: familiar;
   review happens on a separate system; nothing enters the human's machine
   until merged. Against: depends on an outside service; anything the
   credential allows can be pushed; automation on that host may run
   agent-written code.
3. **A read-only mount of the workspace in the human's session.** For:
   browsing with normal tools. Against: the human's own tools parse hostile
   files, and a git-aware shell prompt or editor entering the directory can
   be made to run commands from the repository's configuration.

### C5. Bugs we find in OpenBSD's code
Fuzzing and sanitizers will find upstream bugs. OpenBSD asks for new security
problems by mail to `security@openbsd.org`
([security.html](https://github.com/openbsd/www/blob/master/security.html)).
The [scope survey](../research/scope-survey.md) records an upstream commit
noting that a reporter's proposed patch missed the root cause.
1. **Report privately to OpenBSD first (recommended).** Every report is
   reproduced by a person and carries a root-cause analysis and a minimal
   reproducer. Our public tree takes the fix when theirs is published, with a
   90-day backstop; our own machines may carry it privately meanwhile. For:
   users of both systems are protected together; keeps the trust of the
   upstream whose fixes we inherit (B, F). Against: the public tree lags
   during the wait.
2. **Fix in our public tree at once and tell OpenBSD the same day.** For: our
   users are protected fastest. Against: our commit publishes the bug to
   anyone attacking OpenBSD; damages the relationship we depend on.
3. **No policy; decide for each bug.** For: flexible. Against: improvised
   under pressure, which is when mistakes are made.

### C6. Threat-model scope
`THREAT_MODEL.md` does not say that tier 1 has no graphics, and does not
mention model inference. With GPU drivers out of tier 1, agents can only call
remote models.
1. **State tier 1 as headless with remote models only, and name the model
   provider as a party that sees whatever an agent sends it (recommended).**
   For: honest boundaries; keeps 6.8 M lines of imported graphics code out of
   the trusted base. Against: workspace content leaves the machine by design;
   no offline use.
2. **Add CPU-only local inference to tier 1, inside a cell.** `misc/llama.cpp`
   is in OpenBSD ports. For: data can stay on the machine. Against: slow, and
   limited to small models; model files are untrusted input to a large C++
   parser.
3. **GPU inference in tier 1.** For: capable local models. Against: needs GPU
   drivers in the kernel or device passthrough to a VM; `vmd` has no
   passthrough and the amd64 IOMMU driver is still disabled (AC).

### C7. Name
"nouveau" is the open-source NVIDIA graphics driver. NetBSD ships it
(`sys/external/bsd/drm2/nouveau`); OpenBSD does not. "nouveau" next to "BSD"
therefore reads as that driver.
1. **Treat the name as a working name and settle the final name, with a
   trademark search, before any release artifact exists (recommended).** For:
   name confusion only does harm once there are downloads and package names
   to confuse; decided together with distribution at go-live. Against: every
   public link made before then carries the working name.
2. **Rename now.** For: the cheapest moment, since the public repository is
   days old and has no users. Against: needs a name today; repository, remote
   and index identity change again.
3. **Keep the name and add a line that it is unrelated to the driver.** For:
   no work. Against: the confusion stays; a later forced rename costs more.

**Outcome:** option 2. The project is PukaraBSD from 2026-11-30 (decision AT).
The working name it replaced began with the driver's name, which is why this item was raised.

### C8. Two decision lists
`DECISIONS.md` holds D1 to D10 and the plans index holds A to AM. They do not
contradict each other today, but D4 and D9 already overlap with Q, AJ, AD and
AF.
1. **One list: fold D1 to D10 into the plans index, keep their identifiers,
   mark every decision active or superseded, and make `DECISIONS.md` a
   pointer (recommended).** For: one place to check; two lists cannot drift.
   Against: a one-time edit; the table is already about fifty rows.
2. **One file per decision with a status and supersede links.** For: scales;
   each decision can be reviewed alone. Against: about fifty files; a third
   place where each decision is written, after the table and the plan text.
3. **Keep both and cross-link.** For: nothing to do. Against: two lists to
   check, and they will drift.
