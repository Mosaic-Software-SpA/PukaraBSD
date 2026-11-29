# Suggestions (actionable proposals)

Each is a concrete step we can take; ties go to the most secure option.

- **S1 Mitigation CI gate.** Scripted check that every built binary/kernel has PIE, RELRO, BIND_NOW, stack protector, retguard, pledge/unveil where applicable. Fails build on regression (lesson: a909ce865e, 360f60ecdf).
- **S2 Setuid allowlist.** CI compares installed setuid/setgid set to a short allowlist; target zero.
- **S3 Zero-init everything copied out.** Compiler auto-init + lint on ioctl copyout structs (lesson: ad2a2155b4, df56bb94ae).
- **S4 Privsep library.** One shared library for message framing + mandatory validation helpers + negative-test generator (lesson: a4d3ad7540, 6ad7cb2bdf).
- **S5 Hard caps everywhere.** Every queue/reassembly/handshake buffer has a compile-time and sysctl-tunable cap (down only) (lesson: 8a942bf3b7).
- **S6 Driver tier manifest.** Machine-readable `DRIVERS.tiers` (T1/T2/T3), with required fuzz harness and IOMMU requirement per driver; build only includes T1 by default.
- **S7 Userspace foreign filesystems.** Use rump-style userspace FS for any non-FFS/untrusted media, pledged and unveiled to one device node.
- **S8 Trusted-path prompt service.** Small unprivileged-compromise-resistant daemon + kernel secure-attention key to render elevation prompts that show the exact command; synthetic input rejected.
- **S9 Input provenance bits.** Add origin flag (hw/virtual/synthetic) to wscons events; policy hooks consume it.
- **S10 `agent` label.** Inheritable, non-removable process label consumed by pledge/unveil, pf, and audit.
- **S11 Workspace snapshots.** Automatic append-only snapshots for agent-class writes, enabling rollback.
- **S12 Approval-fatigue controls.** No "always allow"; rate limit on elevation prompts; cool-down after N denials.
- **S13 Red-team harness.** Maintain a corpus of adversarial agent scripts; run in CI against each release.
- **S14 Regression-test-per-bug rule.** No security fix merges without a test in regress/.
- **S15 Finish research passes** (needs access to openbsd.org, marc.info, gnats.netbsd.org): errata classification, tech@/bugs@ thread mining, NetBSD GNATS security PRs.
- **S16 Sign-at-shutdown vs reproducible-pool KARL** decision (plan 14); prefer the one that never leaves a signing key online.
