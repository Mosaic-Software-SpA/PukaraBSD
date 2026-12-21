# 17 Architecture ports
**Scope:** amd64, arm64, riscv64 first (all existing OpenBSD ports). Others only from OpenBSD's own port list; no NetBSD-only architectures (decisions A, D).
**Gate for tier-1 arch:** NX/W^X, ASLR, SMEP/SMAP-equivalent (PAN/PXN), stack protector+retguard, IOMMU, secure boot path, CI hardware/emulator.
**Decisions:** arch lacking the gate is not shipped by default (security over reach). Legacy ports (vax, m68k etc.) maintained as community/unsupported.
**Compat:** arm64 board support via device tree (OpenBSD's fdt drivers); UEFI preferred.

**Decision CG (2026-12-08):** tier 1 is amd64 only. arm64 and riscv64 wait; the conditions for their return are in plan 01, "Cuts".
