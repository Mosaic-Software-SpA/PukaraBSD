# Component plans
The [pre-build audit](pre-build-audit.md) records the findings behind decisions X onward.
Each plan: scope, upstream, historical lessons, decisions (most secure option), compat, tests, open questions.

01 threat-model · 02 kernel-core · 03 syscall-interface · 04 process-credentials-sandboxing · 05 libc-allocator · 06 compiler-toolchain · 07 filesystems · 08 storage-crypto · 09 networking-stack · 10 packet-filter · 11 wireless-bluetooth · 12 crypto-libs · 13 ssh-remote-access · 14 boot-chain · 15 packages-updates · 16 hardware-driver-framework · 17 arch-ports · 18 virtualization · 19 userland-base · 20 authentication · 21 logging-audit-integrity · 22 fuzzing-testing · 23 build-release · 24 vulnerability-response · 25 documentation · **26 ai-agent-safeguards** · licensing

## Decisions
This is the only decision list (decision AU). Rule: when two or more options are viable, choose the most secure, and record the rationale and the rejected options. Every decision is active unless marked superseded. Decisions here override older wording in individual plans. Evidence for A to F: [scope survey](../research/scope-survey.md).

| | Decision | Consequence |
|---|---|---|
| A | **Fork OpenBSD.** NetBSD is a source of selected pieces (rump, veriexec, kernel sanitizers), each ported deliberately; it is not a second base. | One upstream to track. Anything a plan takes from NetBSD is porting work with no upstream maintainer for the result. |
| B | **Follow OpenBSD releases, plus security errata as they appear.** | Two merge points a year. Some upstream fixes never become errata, so plan 24 keeps a memory-safety watch on the development branch. |
| C | **Minimal audited base; the rest as packages.** Base keeps the kernel, libc, crypto libraries, ssh, pf and core tools. | The fuzz and review gates (plan 22) apply to base. The exact base/package list is still to be drawn up (plan 19). |
| D | **Tier-1 hardware uses OpenBSD's own drivers, on a short supported list.** No NetBSD driver ports for tier 1. | Less hardware. Ported drivers can only be tier 2 (plan 16). |
| E | **New mechanisms start in userland.** The counted broker is built on existing pledge/unveil; kernel enforcement is added only where a bypass is demonstrated. | No userland-wide sweep up front (plan 26). |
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
| S | **Cells use a minimal kernel label built from OpenBSD's own parts, with no root inside.** FreeBSD jails are not ported. | First planned kernel change; the exception to E (plan 26). |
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
| AI | **Hybrid signing chain:** a dedicated offline token's key signs the firmware link; every later link needs both a classical and a post-quantum signature. | Post-quantum key held offline; scheme open (plan 14). One exception: AX. |
| AJ | **Approval and administration keys are FIDO2 with a PIN and a touch on every use;** two tokens per person. | U2F-only and OpenPGP-agent keys rejected (plan 23). |
| AK | **The firmware-link key lives on a dedicated offline signing token:** its own key per token, generated on an air-gapped machine without persistent storage; stored sealed and split across two sites. | Not provisioned yet (plans 14, 23). |
| AL | **No record of a signing token's PIN exists;** it is known only to its holder. | Cost: a lost PIN kills that token (plan 23). |
| AM | **Commit-signing keys need a touch for every signature.** | Tightens Z (plan 23). |
| AN | **Foundations first:** reproducible rebuild, signing tools, sanitizer kernel and fuzzing, then cells, proxy and broker, then load-time verification, verified boot and the installer. | "Order of work" below. |
| AO | **Every interface is specified before code; the cell rules and the approval protocol also get machine-checked models.** | "Specifications" below. |
| AP | **Keep OpenBSD's installer and change only what the decisions require.** | Plan 19. |
| AQ | **An agent's work leaves a cell only as a reviewed export through the broker.** | Plan 26. |
| AR | **Bugs found in OpenBSD's code are reported to OpenBSD privately first,** reproduced and explained by a person; fixes offered upstream are written by a person. | Plan 24. |
| AS | **Tier 1 is headless and uses remote models only; the model provider is a named party in the threat model.** | `THREAT_MODEL.md`. |
| AT | **The project is named PukaraBSD** (renamed on 2026-11-30: the working name began with "nouveau", which is the NVIDIA graphics driver, and NetBSD ships it under that name). | A trademark search is still due before the first release. |
| AU | **One decision list:** this table. D1 to D10 moved here from `DECISIONS.md` and keep their identifiers. | `DECISIONS.md` is a pointer. |
| AV | **Agents reach the repository host through a GitHub App** installed on this repository only, with one-hour tokens minted by a person; main accepts changes only by approved pull request. | Enforces Z (plan 23). |
| AW | **One maintainer for now, so no second reviewer.** The review by a person who did not direct the change (Z) is suspended until a second person joins; the maintainer reads and merges every change. | One person both directs and checks changes to the trusted base. What stands in meanwhile is open (plan 23). |
| AX | **The post-quantum requirement yields where a kernel is relinked on the machine:** that one link may carry a classical signature only. | An exception to AI, made so that its conflict with U does not hold up the project. Which key vouches for that link is open (plan 14). |
| AY | **No money is spent for now.** Whatever needs a purchase or a fee is a target, not a present requirement. | Touches AJ, AK, the dedicated build machine (X), a token of its own for the App's key (AV) and legal advice (licensing). None is due before the first signed release. |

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
2. Signing and release tooling with the hybrid signatures (AI), and the written key plan (AA).
3. A debug kernel with the sanitizer (J), syzkaller and the driver harnesses (I).
4. The cell label and its accounting (S, T), then the egress proxy, the broker and the snapshot daemon (P, Q, R, W).
5. Load-time verification (K) and signed relinking (U).
6. Verified boot (AD, AK).
7. The installer (AP).

Specifications for steps 4 and 5 are written during steps 1 to 3 (AO). Rejected: userland agent services first, and verified boot first. Accepted cost: nothing an agent can use until step 4. Not placed by this decision: the base cut (L, M), the package set (AH) and the FUSE servers (H).

## Specifications (decision AO, 2026-11-30)
Six interfaces are specified in writing before any code for them exists: the cell system calls, the accounting interface, the load-time verification list, the broker protocol, the standing-policy language and the signed manifest format. The two that decide security, the cell-label rules and the approval protocol, also get a machine-checked model. Specifications live in `docs/specs/`, created with the first one, and are reviewed by a person under decision Z. Rejected: prose only; prototype first; code and manual pages as the specification.

**Modelling tool (open; options, recommended first).** The two models are different kinds of problem. The cell-label rules are a state machine with invariants: no process leaves its cell, a child never has more than its parent. The approval protocol is an exchange of messages that an attacker on the network or inside a cell tries to subvert.
1. **TLA+ for the cell rules and Tamarin for the approval protocol.** For: each model is checked against the right adversary, every state of a small configuration for the first and a symbolic network attacker with cryptography for the second. Against: two tools to learn and keep working; Tamarin may not terminate on a model, and a 2026 paper reports bugs that make it accept false claims ([ePrint 2026/2683](https://eprint.iacr.org/2026/2683), search excerpt only), so its results need a second look.
2. **TLA+ for both.** For: one tool and one language, widely used for system designs. Against: the attacker and the cryptography are written by hand, so the protocol result is only as good as that hand-written attacker.
3. **Alloy for the cell rules.** For: light, quick to write, good at tree-shaped structures. Against: checks small instances only; a smaller community.
4. **A proof assistant (Isabelle or Lean) for both.** For: proofs that hold at every size, as seL4 has. Against: far more work and skill than one maintainer can spend now.

None of these tools ships in the system, so the licence rule for base (D2) does not apply to them.

Decision E now reads: new mechanisms start in userland, except the cell label and its accounting (S, T) and load-time verification (K), which are kernel work by decision.

## Open choices (2026-11-30)
Options for each are written where the second column points, recommended first. Nothing in this table is decided.

| Choice | Options are in |
|---|---|
| What stands in for the second reviewer (AW) | [plan 23](23-build-release.md) |
| What the maintainer signs; how the touch rule is checked (Z, AM) | [plan 23](23-build-release.md) |
| How the host is kept from letting the App approve or merge (AV) | [plan 23](23-build-release.md) |
| Proof that an enrolled key is real hardware; SSH host keys (AJ) | [plan 23](23-build-release.md) |
| Which key vouches for a kernel relinked on the machine (AX) | [plan 14](14-boot-chain.md) |
| Post-quantum scheme; custody of the post-quantum key (AI) | [plan 14](14-boot-chain.md) |
| Offline token model; RSA key size per machine (AK) | [plan 14](14-boot-chain.md) |
| Modelling tool (AO) | "Specifications" above |
| Broker: first operations, counter storage, accessible approvals, tying an approval to its worker, interruption, policy language | [plan 26](26-ai-agent-safeguards.md) |
| Review of large exports (AQ) | [plan 26](26-ai-agent-safeguards.md) |
| Interpreters and scripts; how packages add entries (K) | [plan 21](21-logging-audit-integrity.md) |
| First supported agents (AH) | [plan 15](15-packages-updates.md) |
| Exceptions to the founding rules | [plan 01](01-threat-model.md) |
| Control-flow protection; order per architecture | plans [02](02-kernel-core.md), [06](06-compiler-toolchain.md) |
| Legal standing of agent-written work | [licensing](licensing.md) |
