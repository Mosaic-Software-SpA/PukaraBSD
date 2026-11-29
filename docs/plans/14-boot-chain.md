# 14 Boot chain
**Scope:** firmware handoff, bootloader, kernel signing, secure/measured boot, rootfs integrity.
**Upstream:** OpenBSD boot, signify; NetBSD boot breadth (UEFI, OF, U-Boot).
**Decisions:** signed kernel+bootloader verified at boot; measured boot into TPM; no boot-time interactive overrides in secure mode; KARL relink signed on install (key held securely) - choose the secure option if relink and signing conflict (sign at shutdown with sealed key, or boot from signed reproducible pool).
**Tests:** tamper tests, rollback protection tests.
