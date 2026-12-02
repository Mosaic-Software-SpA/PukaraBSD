# Suggestions (actionable proposals)

Each is a concrete step we can take; ties go to the most secure option.

- **S1 Mitigation CI gate.** Scripted check that every built binary/kernel has PIE, RELRO, BIND_NOW, stack protector, retguard, pledge/unveil where applicable. Fails build on regression (lesson: a909ce865e, 360f60ecdf).
- **S2 Setuid allowlist.** CI compares installed setuid/setgid set to a short allowlist; target zero.
- **S3 Zero-init everything copied out.** Compiler auto-init + lint on ioctl copyout structs (lesson: ad2a2155b4, df56bb94ae).
- **S4 Privsep library.** One shared library for message framing + mandatory validation helpers + negative-test generator (lesson: a4d3ad7540, 6ad7cb2bdf).
- **S5 Hard caps everywhere.** Every queue/reassembly/handshake buffer has a compile-time and sysctl-tunable cap (down only) (lesson: 8a942bf3b7).
- **S6 Driver tier manifest.** Machine-readable `DRIVERS.tiers` (T1/T2/T3), with required fuzz harness and IOMMU requirement per driver; build only includes T1 by default.
- **S7 Userspace foreign filesystems.** Use fuse(4) userspace servers for any non-FFS/untrusted media, pledged and unveiled to one device node (plan 07, decision H; rump is not ported).
- **S8 Trusted-path prompt service.** *Decided: plan 26, decision Q.* Investigate an independent approval path showing exact operations, targets and counts; do not assume rejecting synthetic input proves human intent.
- **S9 Input provenance bits.** Investigate origin flags (hw/virtual/synthetic) for wscons events as defense in depth, recognizing hardware can be spoofed.
- **S10 `agent` label.** *Decided: plan 26, decision S (cell label).* Inheritable, non-removable process label consumed by pledge/unveil, pf, and audit.
- **S11 Workspace snapshots.** *Decided: plan 07, decision P.* Automatic append-only snapshots for agent-class writes, enabling rollback.
- **S12 Approval-fatigue controls.** No "always allow"; rate limit on elevation prompts; cool-down after N denials.
- **S13 Red-team harness.** Maintain a corpus of adversarial agent scripts; run in CI against each release.
- **S14 Regression-test-per-bug rule.** No security fix merges without a test in regress/.
- **S15 Continue research passes**: classify errata, verify complete tech@/bugs@ threads and fixes, and investigate NetBSD GNATS security PRs. See the [mailing-list sample](docs/research/openbsd-mailing-list-lessons.md); use conservative, sequential archive access and honor server limits.
- **S16 Sign-at-shutdown vs reproducible-pool KARL** *(decided: plan 14, decision U)* decision (plan 14); prefer the one that never leaves a signing key online.
- **S17 Counted approvals.** Prototype the broker and pledged workers in plan 26: bind each approval to one typed operation, exact targets, a human-approved maximum and expiry; atomically consume a shared durable budget before dispatch. Deny unsupported operations rather than running arbitrary privileged commands.
- **S18 Sandbox launch audit.** Test `execpromises`, locked unveil, open descriptors, descriptor passing and fork/exec transitions. Never assume a parent pledge remains active across exec without configured `execpromises`.
- **S19 Manual-driven network/resource tests.** Verify pf rules for all protocols and pre-opened sockets, and test enforced hard resource limits instead of assuming RSS limits work.
- **S20 Lifetime and bounds regression corpus.** Test exact allocation boundaries, hostile device lengths, shared-memory counter wrap, object removal across blocking calls and authorization-budget races; use the [upstream cases](docs/research/openbsd-mailing-list-lessons.md) as evidence, not as claims of local coverage.
