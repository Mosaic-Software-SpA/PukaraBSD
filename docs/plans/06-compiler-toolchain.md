# 06 Compiler toolchain
**Scope:** clang/LLVM (retguard, zero-call-used-regs, stack protector, CFI), linker (lld), reproducible builds.
**Upstream:** OpenBSD llvm patches (retguard 15572fcf8c, 03eca72d1e, a909ce865e).
**Lessons:** mitigations break on compiler upgrades; must be tested.
**Decisions:** hardening flags are default-on and not removable by Makefile flags for base; `-ftrivial-auto-var-init=zero`, PIE, RELRO, BIND_NOW, CFI where supported; deterministic builds.
**Tests:** CI asserts binaries contain mitigations (scripted checks); bootstrap from source documented.
**Open:** shadow-stack / CET / PAC / BTI adoption order per arch.
