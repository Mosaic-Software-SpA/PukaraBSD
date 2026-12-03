# Component plans
The [pre-build audit](pre-build-audit.md) records the findings behind decisions X onward. The [second audit](second-audit.md) of 2026-12-01 records 41 further findings in the plans, each with options; none of them is decided yet. The [third audit](third-audit.md) of 2026-12-03 checks the alpha pass against the plans, and the plans against the business's use; none of its options is decided either.
Each plan: scope, upstream, historical lessons, decisions (most secure option), compat, tests, open questions.

01 threat-model · 02 kernel-core · 03 syscall-interface · 04 process-credentials-sandboxing · 05 libc-allocator · 06 compiler-toolchain · 07 filesystems · 08 storage-crypto · 09 networking-stack · 10 packet-filter · 11 wireless-bluetooth · 12 crypto-libs · 13 ssh-remote-access · 14 boot-chain · 15 packages-updates · 16 hardware-driver-framework · 17 arch-ports · 18 virtualization · 19 userland-base · 20 authentication · 21 logging-audit-integrity · 22 fuzzing-testing · 23 build-release · 24 vulnerability-response · 25 documentation · **26 ai-agent-safeguards** · licensing

## Decisions
This is the only decision list (decision AU). Rule: when two or more options are viable, choose the most secure, and record the rationale and the rejected options. Every decision is active unless marked superseded. Decisions here override older wording in individual plans. Evidence for A to F: [scope survey](../research/scope-survey.md).

| | Decision | Consequence |
|---|---|---|
| A | **Fork OpenBSD.** NetBSD is a reference for selected pieces, each taken deliberately; it is not a second base. As later decisions settled them: the kernel address sanitizer is ported (J), rump is not (I), and load-time verification is our own code with veriexec as the reference (K). | One upstream to track. Anything a plan takes from NetBSD is porting work with no upstream maintainer for the result. |
| B | **Follow OpenBSD releases, plus security errata as they appear.** | Two merge points a year. Some upstream fixes never become errata, so plan 24 keeps a memory-safety watch on the development branch. |
| C | **Minimal audited base; the rest as packages.** Base keeps the kernel, libc, crypto libraries, ssh, pf and core tools. | The fuzz and review gates (plan 22) apply to base. The exact base/package list is still to be drawn up (plan 19). |
| D | **Tier-1 hardware uses OpenBSD's own drivers, on a short supported list.** No NetBSD driver ports for tier 1. | Less hardware. Ported drivers can only be tier 2 (plan 16). |
| E | **New mechanisms start in userland.** The counted broker is built on existing pledge/unveil; kernel enforcement is added only where a bypass is demonstrated. | No userland-wide sweep up front (plan 26). Amended: S, T and K are kernel work by decision (see below the table). |
| F | **Inherit upstream errata; run our own process for code we changed or added.** Our own automated bug-finding is added once base is stable. | Response load follows our divergence (plan 24). |
| G | **Graphics and desktop are phase 2**, out of tier 1 (plan 16). | Tier 1 is text console and serial. |
| H | **Foreign filesystems go through fuse(4)** with a sandboxed server each; in-kernel msdos only for our own EFI system partition. | Servers must be written or packaged; FAT and ISO 9660 first (plan 07). |
| I | **Kernel fuzzing: syzkaller on our kernel, plus userspace harnesses for tier-1 driver parsers.** Emulated hostile devices later, USB first. rump is not ported. | Plans 16, 22. |
| J | **Port KASAN, amd64 first, debug kernels only.** | Touches pmap and allocators; re-validated each merge (plan 22). |
| K | ~~No kernel integrity code in tier 1~~ Superseded; see K (revised) below. | |
| K (revised) | **Load-time verification in the kernel is in tier 1.** | Reverses the earlier K; follows from U (plan 21). |
| L | **Conservative base cut now, deeper later.** Perl, smtpd, httpd, relayd and vmd stay for now. | List in plan 19. |
| M | **Moved software stays in the tree and ships as optional install sets.** | Clean merges; gates cover the base set only (plan 19). |
| N | **We own release engineering.** First milestone: reproducible rebuild of an unmodified OpenBSD release under our keys. Binary and image distribution is decided at go-live. | Plan 23. |
| O | **`unwind` stays off by default** and ships in the optional sets. Agent cells get no DNS. | Plans 19, 26. |
| P | **Workspace snapshots use a content-addressed chunk store** kept by a snapshot daemon outside every cell. | Deduplicated and incremental without a new filesystem (plan 07). |
| Q | **Approval path:** signed standing policy plus a separate approval session by default; a reserved console screen and a separate display device are optional, chosen at setup and changeable later. | Plan 26. |
| R | **Default cell policy** is the most secure setting that still lets a coding agent work; it fails closed. | Plan 26. |
| S | **Cells use a minimal kernel label built from OpenBSD's own parts, with no root inside.** FreeBSD jails are not ported. | First planned change to what the kernel enforces; the exception to E. The reason first recorded, that `unveil` does not survive exec, was wrong ([second audit](second-audit.md), finding 17); the label is needed for what `unveil` does not cover (plan 26). |
| T | **Resource caps are enforced in the kernel on the cell tree.** | Human caps all agents; agents cap sub-agents within their share (plan 04). |
| U | **Signed relinking:** verify inputs, sign outputs with a TPM key locked after early boot; a release-signed pool where there is no TPM. | Needs a real TPM driver and bootloader verification (plan 14). |
| V | **A VM wraps the cell on amd64 bare metal;** elsewhere the cell is the boundary and the level is reported. Policy may require the VM level and then fails closed. | Plan 26. |
| W | **C for kernel changes, Rust for new security-critical userland.** | Rust toolchain becomes a build dependency of base (plan 06). |
| X | **First builder is an OpenBSD guest under QEMU.** No release key is used on it; dedicated hardware before the first signed release. | Plan 23. |
| Y | **ISC licence for everything we write**, with DCO sign-off on commits. | `LICENSE`, licensing.md. |
| Z | **Human review and signed commits for the trusted computing base; agents never push to main.** | Plan 23. The independent review is suspended while there is one maintainer (AW). |
| AA | **A written key-management plan before the first signed build.** | Plan 23. |
| AB | **One workspace filesystem made at install; a directory and quota per cell.** | Keeps securelevel 2 (plans 07, 26). |
| AC | **Enable and validate the amd64 IOMMU driver as a tier-1 gate.** | Plan 16. |
| AD | **Our own Secure Boot keys, enrolled in firmware.** Custody is decision AK. | Plan 14. |
| AE | **A VM cell's workspace lives in its disk image; results leave as reviewed exports.** | Plan 18. |
| AF | **Tier-1 storage: passphrase disk encryption as shipped, TPM sealing later, no suspend or hibernate.** | Plans 02, 08. |
| AG | **Two sshd instances, both off until setup:** administration and a broker-only approval endpoint. | Plan 13. |
| AH | **A small curated package set that we build and sign.** | Plan 15. |
| AI | **One signing chain of a stated minimum strength:** a dedicated offline token's RSA key signs the firmware link; every later link made with a release key carries one Ed25519 signature, and the link made on the machine is signed by its TPM key (U, BA); nothing weaker than about 128 bits is accepted; every signed object names its algorithm, so that one can be replaced by a signed update. | Revised on 2026-12-01 (BV). Release keys are short-lived and signed by an offline root (AA) (plan 14). |
| AJ | **Approval and administration keys are FIDO2 with a PIN and a touch on every use;** two tokens per person. | U2F-only and OpenPGP-agent keys rejected (plan 23). |
| AK | **The firmware-link key lives on a dedicated offline signing token:** its own key per token, generated on an air-gapped machine without persistent storage; stored sealed and split across two sites. | Not provisioned yet (plans 14, 23). |
| AL | **No record of a signing token's PIN exists;** it is known only to its holder. | Cost: a lost PIN kills that token (plan 23). |
| AM | **Commit-signing keys need a touch for every signature.** | Tightens Z (plan 23). |
| AN | **Foundations first:** reproducible rebuild, signing tools, sanitizer kernel and fuzzing, then cells, proxy and broker, then load-time verification, verified boot and the installer. | "Order of work" below. |
| AO | **The interfaces named under "Specifications" are specified before code; the cell rules and the approval protocol also get machine-checked models.** | Six are named below. The [second audit](second-audit.md) proposes more: the egress proxy, the machine-signed record and the TPM policy. |
| AP | **Keep OpenBSD's installer and change only what the decisions require.** | Plan 19. |
| AQ | **An agent's work leaves a cell only as a reviewed export through the broker.** | Plan 26. |
| AR | **Bugs found in OpenBSD's code are reported to OpenBSD privately first,** reproduced and explained by a person; fixes offered upstream are written by a person. | Plan 24. |
| AS | **Tier 1 is headless and uses remote models only; the model provider is a named party in the threat model.** | `THREAT_MODEL.md`. |
| AT | **The project is named PukaraBSD** (renamed on 2026-11-30: the working name began with "nouveau", which is the NVIDIA graphics driver, and NetBSD ships it under that name). | A trademark search is still due before the first release. |
| AU | **One decision list:** this table. D1 to D10 moved here from `DECISIONS.md` and keep their identifiers. | `DECISIONS.md` is a pointer. |
| AV | **Agents reach the repository host through a GitHub App** installed on this repository only, with one-hour tokens minted by a person; main accepts an agent's changes only by approved pull request; the maintainer's signed merge goes in by the administrator's right (BB). | Enforces Z (plan 23). |
| AW | **One maintainer for now, so no second reviewer.** The review by a person who did not direct the change (Z) is suspended until a second person joins; the maintainer reads and merges every change. | One person both directs and checks changes to the trusted base. What stands in meanwhile: AZ. |
| AX | **Withdrawn on 2026-12-01.** It was an exception to the first form of AI, which BV replaced. | A kernel relinked on the machine is signed by the machine's TPM key (U, BA). |
| AY | **No money is spent for now.** Whatever needs a purchase or a fee is a target, not a present requirement. | Touches AJ, AK, the dedicated build machine (X), a token of its own for the App's key (AV) and legal advice (licensing). None is due before the first signed release. |
| AZ | **A second read after a day's wait, and a review by an agent that took no part, stand in for the second reviewer** on changes to the trusted base. | Fills the gap that AW leaves, until a second person joins. What an automated reviewer finds is a claim: each finding is checked against the code before anything is changed (plan 23). |
| BA | **The machine's TPM key vouches for a kernel relinked on the machine.** | Decision U as written. Machines without a TPM keep the pool of kernels linked in advance (plan 14). |
| BB | **The maintainer signs one merge for each pull request,** made on their own machine and pushed by them. | Settles what "signed by a human-held key" (Z) covers: the merge is signed, the agent's commits inside it are not. The push uses the administrator's right, so the pull-request rule gates agents and not the maintainer (plan 23). |
| BC | **The touch rule for commit signing (AM) is a rule the key holder follows for now;** signing moves to an SSH key in a FIDO2 token once one can be bought (AY). | Until then nobody can check it (plan 23). |
| BD | **The model of the offline signing token is chosen when it can be bought,** by testing a candidate against the written requirements. | Boot-chain work before then uses test keys only (plan 14). |
| BE | **The firmware-link key is RSA of 3072 bits or more on every machine.** A machine whose firmware rejects that size is not supported. | Hardware is excluded for a firmware limit; how much is unknown until machines are tested, the QEMU guest first (plan 14). |
| BF | **The broker first mediates only operations whose whole effect is named by typed arguments.** Everything else is refused. | There is no "run this program as root". Work that needs an operation off the list waits until one is added (plan 26). |
| BG | **The broker's counters are kept in an append-only, hash-chained journal, flushed before each dispatch,** and bound to a TPM counter once the driver exists. | Fails closed after a crash. Until the TPM counter exists, restoring an old disk image replays an old journal (plan 26). |
| BH | **For people who cannot use the default means of approval: one mechanism made usable is the default, and a second mechanism, such as a one-time code, is an option the operator can turn on.** Help text describes both. | The second is the weaker one, because a code is not bound to the request shown; it is off unless turned on. What it is exactly and what it may approve are open (plan 26). |
| BI | **An approval is tied to its worker by content hash by default; by path and by release are supported as well, and the operator chooses.** Help text and documentation describe all three. | The other two trust more. Choosing one is a visible departure from a default (BN) (plan 26). |
| BJ | **Workers are short transactions with one commit point.** | A stop before that point undoes everything; after it the worker finishes. Every worker has to be written this way (plan 26). |
| BK | **The standing policy is written in a small declarative format of our own, with Cedar as the reference.** | Where our format has to settle a question that Cedar has settled, Cedar's answer is read first and a departure is written down. No Cedar code is used (plan 26). |
| BL | **An export has a size limit, and generated files are verified by generating them again in a clean cell.** | A person reads every line that a person can judge. Regeneration is new code for each kind of generated file (plan 26). |
| BM | **The first supported agents are Codex and Crush, both.** | Two toolchains to build and pin, Rust and Go. Crush's licence restricts competing use: a legal question to answer before anything is distributed (plan 15, licensing). |
| BN | **Exceptions to the founding rules have two levels, both visible:** an entry in this list for the project, an approved and logged operation on a machine. An operator may switch the approval off for a machine, at setup or in its configuration; the record and the display stay. | No rule is weakened silently. With the approval off, root on the host is enough to depart from a default. How the switch is changed after setup: BU. |
| BO | **Control-flow protection: ship what OpenBSD ships, measure kCFI on the debug kernel, then decide.** | Forward-edge protection stays coarse meanwhile (plan 02). |
| BP | **A protection we add is brought to every tier-1 architecture at once.** | No architecture lags. Three times the work before anything is tested, and builders for arm64 and riscv64 are needed from the start (plan 06). |
| BQ | **The host is kept from letting the App approve or merge by two settings together:** only the maintainers may push to main, and a code owner, a team of people, must approve every pull request. | Each closes the path alone. A pull request that the maintainer opens can be approved by nobody and goes in by the administrator's right. The settings are made by hand on the host (plan 23). |
| BR | **Interpreters in base ask the kernel before they run a file, built in stages:** the kernel checks first, then the shell. | Changes to the shell are merged again at each release. How Perl is covered, and the strict mode that refuses commands given on a command line, are decided later (plan 21). |
| BS | **Packages add entries through their own signed lists, taken in only at early boot, and those entries are valid only inside a cell.** | What may run cannot grow on a running system. A reboot to add a tool, which stops every cell. Base may need packages at build time only (plan 21). |
| BT | **Models are written in TLA+ first; Tamarin is added for the approval protocol** when its messages are written down and before the protocol is called stable. | Until then the protocol is checked against a hand-written attacker only. A second tool to learn later. |
| BU | **Switching off the approval of departures (BN) is itself an approved operation; switching it on again needs none.** | Root on the host cannot remove the check alone. An operator who has lost the approval key can switch it off only through recovery (AA) (plan 01). |
| BV | **Decision AI is revised: one signature for each link, a minimum strength, and algorithms that can be replaced.** The second signature scheme that AI first asked for is dropped. | AX is withdrawn. The choices about that scheme and its key are closed, and so is the one about SSH host keys, which stay Ed25519 as OpenBSD ships them. What the replacement says was written by the agent at the maintainer's direction (plan 14). |
| BW | **The machine's TPM key vouches for everything in the machine-signed record:** the relinked kernel, the relinked libraries and the entries for machine-local files. | More than the kernel rests on a key that lives in the machine (plan 14). OpenBSD also relinks twelve executables; whether they stay relinked and are covered is open ([second audit](second-audit.md), finding 9). |
| BX | **Login shells on the host carry the flag that makes a shell refuse unlisted files.** | Nothing can drop the flag. An operator's own scripts run in a cell or are listed through an approved operation (plan 21). |

### Founding decisions (D1 to D10)
Made before the project-level decisions above and moved here from `DECISIONS.md` (decision AU). All are active; the last column says where each is now worked out.

| ID | Decision | Rejected (less secure) | Rationale | Now detailed in |
|----|----------|------------------------|-----------|-----------------|
| D1 | Base = OpenBSD. Tier-1 hardware uses OpenBSD's own drivers; NetBSD is a reference and a source of selected ported pieces (revised 2026-11-30) | NetBSD base; merged tree; NetBSD driver ports in tier 1 | OpenBSD's mitigations and audit culture are deeper by default | A, D |
| D2 | Permissive licenses only in base | GPL/CDDL components | Auditability, avoids un-reviewable imports | Y, W, [licensing](licensing.md) |
| D3 | Drivers are tiered; unsafe-DMA / unsigned-firmware drivers off by default | Enable everything | Compatibility via opt-in, not default exposure | D, AC |
| D4 | Independent trusted approval bound to the operation, target and count | Password-only / scriptable prompts | Hardware input or FIDO2 touch alone does not establish human intent | Q, AJ |
| D5 | Sessions start confined; privileged work uses separate narrowly scoped workers | Unconfined login or elevated agent shell | Blast-radius minimization | R, S |
| D6 | Synthetic input cannot confirm trusted prompts; hardware input is not proof of intent | Treat all input as trusted | Reduces software injection risk, but not device spoofing or human manipulation | Q |
| D7 | Bluetooth, wireless, USB storage auto-mount, and remote services off by default | On by default | Attack surface | AG |
| D8 | Default-deny egress per user/label | Default-allow egress | Exfiltration control | R |
| D9 | Full-disk encryption + signed/measured boot by default | Optional | Physical adversary | U, AD, AF, AI, AK |
| D10 | Use a separate, fail-closed counted-authorization broker with pledged workers | Treat pledge promises or doas authentication as a usage counter | OpenBSD pledge has no counter and cannot regain revoked promises; each operation must be mediated | Q, [plan 26](26-ai-agent-safeguards.md) |

## Order of work (decision AN, 2026-11-30)
Foundations first. Each step starts when the one before it works.
1. A reproducible rebuild of an unmodified OpenBSD release under our keys (N), on the QEMU builder (X). The kernel build embeds user, host and date (`sys/conf/newvers.sh`), so this already needs patches.
2. Signing and release tooling (AI), and the written key plan (AA).
3. A debug kernel with the sanitizer (J), syzkaller and the driver harnesses (I).
4. The cell label and its accounting (S, T), then the egress proxy, the broker and the snapshot daemon (P, Q, R, W).
5. Load-time verification (K) and signed relinking (U).
6. Verified boot (AD, AK).
7. The installer (AP).

Specifications for steps 4 and 5 are written during steps 1 to 3 (AO). Rejected: userland agent services first, and verified boot first. Accepted cost: nothing an agent can use until step 4. Not placed by this decision: the base cut (L, M), the package set (AH) and the FUSE servers (H).

## Specifications (decision AO, 2026-11-30)
Six interfaces are specified in writing before any code for them exists: the cell system calls, the accounting interface, the load-time verification list, the broker protocol, the standing-policy language and the signed manifest format. The two that decide security, the cell-label rules and the approval protocol, also get a machine-checked model. Specifications live in `docs/specs/`, created with the first one, and are reviewed by a person under decision Z. Rejected: prose only; prototype first; code and manual pages as the specification.

**Modelling tool (decision BT, 2026-12-01: option 1, in two steps).** The two models are different kinds of problem. The cell-label rules are a state machine with invariants: no process leaves its cell, a child never has more than its parent. The approval protocol is an exchange of messages that an attacker on the network or inside a cell tries to subvert.
1. **TLA+ for the cell rules and Tamarin for the approval protocol.** For: each model is checked against the right adversary, every state of a small configuration for the first and a symbolic network attacker with cryptography for the second. Against: two tools to learn and keep working; Tamarin may not terminate on a model, and a 2026 paper reports bugs that make it accept false claims ([ePrint 2026/2683](https://eprint.iacr.org/2026/2683), search excerpt only), so its results need a second look. **Chosen.**
2. **TLA+ for both.** For: one tool and one language, widely used for system designs. Against: the attacker and the cryptography are written by hand, so the protocol result is only as good as that hand-written attacker.
3. **Alloy for the cell rules.** For: light, quick to write, good at tree-shaped structures. Against: checks small instances only; a smaller community.
4. **A proof assistant (Isabelle or Lean) for both.** For: proofs that hold at every size, as seL4 has. Against: far more work and skill than one maintainer can spend now.

The two steps: TLA+ comes first, for the cell rules and for the broker's counters, which are a state machine with crashes and restarts (decision BG). Tamarin comes when the approval protocol's messages are written down, and before that protocol is called stable; until then the protocol is modelled in TLA+ with a hand-written attacker, as in option 2. With one maintainer (decision AW) a model checks something only if that person can read it, which speaks for learning one tool well before a second.

None of these tools ships in the system, so the licence rule for base (D2) does not apply to them.

Decision E now reads: new mechanisms start in userland, except the cell label and its accounting (S, T) and load-time verification (K), which are kernel work by decision.

## Open choices (2026-12-01)
Twenty of the choices listed here on 2026-11-30, and one found in review on 2026-12-01, were decided on 2026-12-01 (decisions AZ to BT; BU followed from BN the same day). These are still open. Options for each are written where the second column points, recommended first, unless the row says otherwise. The last six rows were raised by the second automated review of pull request 1.

| Choice | Options are in |
|---|---|
| Proof that an enrolled key is real hardware (AJ) | [plan 23](23-build-release.md) |
| How Perl is covered; the strict mode for interpreters (BR) | [plan 21](21-logging-audit-integrity.md), options to be written when the code has been read |
| What the second approval mechanism is and what it may approve (BH) | [plan 26](26-ai-agent-safeguards.md) |
| Legal standing of agent-written work; whether Crush may be shipped (BM) | [licensing](licensing.md) |
| Perl's licence in base (D2, L) | [licensing](licensing.md) |
| How a changed machine-local file gets its entry (BR, U) | [plan 21](21-logging-audit-integrity.md) |
| What tells the bootloader which machine key to trust (U, BA) | [plan 14](14-boot-chain.md) |
| How a running VM's disk image is snapshotted (P) | [plan 07](07-filesystems.md) |
| What a bundle may carry; who chooses the regeneration command (AQ, BL) | [plan 26](26-ai-agent-safeguards.md); for the second, see also finding 29 of the second audit |
| The relink stage and the state the machine key is bound to (U, BA, BW): findings 1, 2, 8, 9, 11 | [second audit](second-audit.md) |
| Rollback protection, recovery and the update path: findings 3, 4, 5 | [second audit](second-audit.md) |
| Who signs a release and where the release root lives; the Secure Boot keys; firmware: findings 6, 7, 12 | [second audit](second-audit.md) |
| Which files in `/etc` are verified; the scope of the kernel's check; the audit log's anchor: findings 10, 13, 14 | [second audit](second-audit.md) |
| The egress proxy; how a VM cell reaches the broker: findings 15, 16 | [second audit](second-audit.md) |
| File confinement and the per-cell file view (S): findings 17, 25 | [second audit](second-audit.md) |
| What an approval binds; the broker's own state; operator operations; the standing policy; what is shown; approval paths 2 and 3 (Q, BF, BN, BU): findings 18 to 23 | [second audit](second-audit.md) |
| Import and export; resources; the snapshot store; attaching to a cell: findings 24, 26, 27, 28 | [second audit](second-audit.md) |
| One maintainer and the release keys; verifying the signed merge; embargoed bugs; time to ship a fix; the order of work (AL, AW, BB, AR, AZ, AN): findings 30 to 34 | [second audit](second-audit.md) |
| riscv64 and the tier-1 gate; BP against J and V; the install kernel's flags; the IOMMU rule (BP, J, V, AC): findings 35 to 38 | [second audit](second-audit.md) |
| Hardening items with no decision behind them; exceptions to founding rules, among them whether tier 1 requires a TPM; licences of `libreadline`, `libiberty`, `texinfo` and LibreSSL's advertising clause; target times for fixes; where CI runs: findings 33, 39, 40, 41 | [second audit](second-audit.md) |
