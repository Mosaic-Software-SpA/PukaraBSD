# Ideas (speculative / long-term)

- **I1 Capability-based successor to pledge/unveil**: unforgeable handles passed explicitly, so ambient authority disappears (helps against agents).
- **I2 Memory-safe rewrites** of high-risk components (parsers, daemons, FS drivers) in Rust/safe subsets, running as isolated services.
- **I3 Microkernel-style driver isolation**: run all non-essential drivers in userspace processes behind IOMMU (generalize rump).
- **I4 Hardware-attested input**: investigate authenticated devices for reducing input spoofing, while acknowledging they cannot prove human intent or prevent coercion.
- **I5 Intent-bound approvals**: independently reviewed displays for typed operations and targets; investigate cryptographic binding to the broker's counted authorization, without assuming the token itself displays or understands the request.
- **I6 Behavioral anomaly detector in kernel**: flags agent-like patterns (superhuman input rates, scripted GUI traversal).
- **I7 Per-process encrypted memory / ARM MTE / CHERI** adoption for hardware that supports it.
- **I8 Verified boot to userland**: dm-verity-like signed read-only root, writable state on separate encrypted volume.
- **I9 Veriexec-style execution policy** (NetBSD idea): only signed/hashed binaries may exec, with agent-class stricter.
- **I10 Formal verification** of the pledge/unveil/label policy engine.
- **I11 Honeypot credentials/files** that trigger alerts when touched by agent-class processes.
- **I12 Transparency log for all system updates and config changes.**
- **I13 Side-channel mitigations roadmap** (SMT off by default, flush on context switch, constant-time crypto).
- **I14 Multi-person approval** for high-impact actions on managed fleets.
