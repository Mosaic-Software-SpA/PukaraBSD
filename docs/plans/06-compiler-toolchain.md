# 06 Compiler toolchain
**Scope:** clang/LLVM (retguard, zero-call-used-regs, stack protector, CFI), linker (lld), reproducible builds.
**Upstream:** OpenBSD llvm patches (retguard 15572fcf8c, 03eca72d1e, a909ce865e).
**Lessons:** mitigations break on compiler upgrades; must be tested.
**Decisions:** hardening flags are default-on and not removable by Makefile flags for base; `-ftrivial-auto-var-init=zero`, PIE, RELRO, BIND_NOW, CFI where supported; deterministic builds.
**Tests:** CI asserts binaries contain mitigations (scripted checks); bootstrap from source documented.
**Open:** shadow-stack / CET / PAC / BTI adoption order per arch.
**Languages (decision W, 2026-11-30):** kernel changes are C, in OpenBSD style. New security-critical userland components (the broker, the egress proxy, the snapshot daemon, FUSE servers) are Rust, because they parse hostile input and memory errors are still the largest bug classes in C code ([scope survey](../research/scope-survey.md)). Costs accepted: a Rust toolchain becomes a build dependency of base; it must be pinned and its bootstrap chain documented, since the compiler builds from a previous compiler binary; third-party crates are vendored into the tree, kept to a minimum and reviewed like any import; `unsafe` needs a written justification and review. Existing OpenBSD code is not rewritten.
