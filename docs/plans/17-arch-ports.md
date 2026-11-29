# 17 Architecture ports
**Scope:** amd64, arm64, riscv64 first; then others from NetBSD's list on demand.
**Gate for tier-1 arch:** NX/W^X, ASLR, SMEP/SMAP-equivalent (PAN/PXN), stack protector+retguard, IOMMU, secure boot path, CI hardware/emulator.
**Decisions:** arch lacking the gate is not shipped by default (security over reach). Legacy ports (vax, m68k etc.) maintained as community/unsupported.
**Compat:** arm64 board support via device tree (NetBSD evbarm approach); UEFI preferred.
