# Pre-build audit

Audit of the plans and repository on 2026-11-30, before any code is imported.
Facts were checked against the local `openbsd-src/` clone at
[`5da2b32c6c`](https://github.com/openbsd/src/tree/5da2b32c6c831b22e0ebcca32dd58184789e4fc9)
and against [`openbsd/ports` at `39d8a555f4`](https://github.com/openbsd/ports/tree/39d8a555f44cc9959b3506c90968442527eff3cb).
Each finding lists options with the security-first recommendation first.
Nothing here is decided until it appears in the [decision table](README.md).

**Outcome (2026-11-30):** the first option was chosen for every finding in sections A and B, except A1, where the QEMU guest (option 2) was chosen for now with dedicated hardware required before the first signed release. They are decisions X to AH. Section C is still open.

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
   servers. Against: no laptop sleep.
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

## C. Missing pieces with no choice to make yet

- **Order of work.** No milestones exist beyond "rebuild an unmodified
  release". Recommended order, security first: reproducible unmodified build;
  signing and release tooling; sanitizer kernel and syzkaller; then the cell
  label, proxy and broker; then verified boot. Doing kernel changes before the
  sanitizer kernel exists means writing them without the best bug detector.
  The kernel build embeds user, host and date (`sys/conf/newvers.sh`), so even
  the first milestone needs patches.
- **Specifications.** Nothing defines the cell system calls, the accounting
  interface, the load-time verification list, the broker protocol, the
  standing-policy language or the signed manifest format. Each is a kernel or
  wire interface that is expensive to change later.
- **Installer and first boot.** Mentioned only in plan 19's scope. It has to
  deliver default disk encryption, set selection, the approval-path choice and
  key enrolment.
- **How a person uses an agent's work.** Decision R says the human does not
  execute workspace content from their own session. There is no design yet for
  reviewing, exporting or running it, or for editing remotely when tier 1 has
  no graphics.
- **Relations with OpenBSD.** Fuzzing and sanitizers will find upstream bugs.
  Plan 24 does not yet say that they are reported to OpenBSD privately first.
- **Threat-model scope.** `THREAT_MODEL.md` does not yet state that tier 1 has
  no graphics, or whether local model inference is in scope. With GPU drivers
  out of tier 1, agents can only call remote models.
- **Name.** "nouveau" is also the name of the open-source NVIDIA graphics
  driver project; worth a trademark check before a public launch.
- **Two decision logs.** `DECISIONS.md` holds D1 to D10 and the plans index
  holds A to W. They do not conflict today, but there is no single list.
