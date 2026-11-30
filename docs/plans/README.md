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
| Z | **Human review and signed commits for the trusted computing base; agents never push to main.** | Plan 23. |
| AA | **A written key-management plan before the first signed build.** | Plan 23. |
| AB | **One workspace filesystem made at install; a directory and quota per cell.** | Keeps securelevel 2 (plans 07, 26). |
| AC | **Enable and validate the amd64 IOMMU driver as a tier-1 gate.** | Plan 16. |
| AD | **Our own Secure Boot keys, enrolled in firmware.** Custody is decision AK. | Plan 14. |
| AE | **A VM cell's workspace lives in its disk image; results leave as reviewed exports.** | Plan 18. |
| AF | **Tier-1 storage: passphrase disk encryption as shipped, TPM sealing later, no suspend or hibernate.** | Plans 02, 08. |
| AG | **Two sshd instances, both off until setup:** administration and a broker-only approval endpoint. | Plan 13. |
| AH | **A small curated package set that we build and sign.** | Plan 15. |
| AI | **Hybrid signing chain:** a dedicated offline token's key signs the firmware link; every later link needs both a classical and a post-quantum signature. | Post-quantum key held offline; scheme open (plan 14). |
| AJ | **Approval and administration keys are FIDO2 with a PIN and a touch on every use;** two tokens per person. | U2F-only and OpenPGP-agent keys rejected (plan 23). |
| AK | **The firmware-link key lives on a dedicated offline signing token:** its own key per token, generated on an air-gapped machine without persistent storage; stored sealed and split across two sites. | Not provisioned yet (plans 14, 23). |
| AL | **No record of a signing token's PIN exists;** it is known only to its holder. | Cost: a lost PIN kills that token (plan 23). |
| AM | **Commit-signing keys need a touch for every signature.** | Tightens Z (plan 23). |
| AU | **One decision list:** this table. D1 to D10 moved here from `DECISIONS.md` and keep their identifiers. | `DECISIONS.md` is a pointer. |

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

Decision E now reads: new mechanisms start in userland, except the cell label and its accounting (S, T) and load-time verification (K), which are kernel work by decision.
