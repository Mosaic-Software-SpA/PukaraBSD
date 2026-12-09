# 06 Compiler toolchain
**Scope:** clang/LLVM (retguard, zero-call-used-regs, stack protector, CFI), linker (lld), reproducible builds.
**Upstream:** OpenBSD llvm patches (retguard 15572fcf8c, 03eca72d1e, a909ce865e).
**Lessons:** mitigations break on compiler upgrades; must be tested.
**Decisions:** hardening flags are default-on and not removable by Makefile flags for base; `-ftrivial-auto-var-init=zero`, PIE, RELRO, BIND_NOW, CFI where supported; deterministic builds.
**Tests:** CI asserts binaries contain mitigations (scripted checks); bootstrap from source documented.
**Order of adoption per architecture (decision BP, 2026-12-01: option 3).** The base compiler already turns these on for OpenBSD userland by default (`gnu/llvm/clang/lib/Driver/ToolChains/Clang.cpp` at `5da2b32c6c`): on amd64, indirect-branch tracking with jump tables off; on arm64, return-address signing for non-leaf functions and branch-target identification. What is open is the order for anything we add (plan 02), not for these.
1. **amd64, then arm64, then riscv64; a protection counts as done only when it is on for every tier-1 architecture or its absence is stated in the release notes.** For: follows every other foundation, since the builder, the sanitizer kernel and the VM cell are amd64 first; nothing is called finished on one architecture alone. Against: arm64 waits, though its hardware features are the stronger ones.
2. **arm64 first.** For: pointer authentication and branch-target identification are in the hardware and the compiler already, and the arm64 kernel is built with only the second today, so there is a gain to look at straight away. Against: the builder and the test machines are amd64.
3. **All at once.** For: no architecture lags. Against: three times the work before anything is tested. **Chosen.**

What decision BP brings with it. The builder of decision X is an amd64 guest, so arm64 and riscv64 need builders and test guests of their own from the start; on the one machine there is, those are emulated, which is slow and has not been tried. Each gate, the sanitizer kernel included, runs on three architectures before a protection counts as done. Where an architecture's hardware has no counterpart for a protection, "at once" cannot apply, and the release notes say so.

**Languages (decision W, 2026-11-30):** kernel changes are C, in OpenBSD style. New security-critical userland components (the broker, the egress proxy, the snapshot daemon, FUSE servers) are Rust, because they parse hostile input and memory errors are still the largest bug classes in C code ([scope survey](../research/scope-survey.md)). Costs accepted: a Rust toolchain becomes a build dependency of base; it must be pinned and its bootstrap chain documented, since the compiler builds from a previous compiler binary; third-party crates are vendored into the tree, kept to a minimum and reviewed like any import; `unsafe` needs a written justification and review. Existing OpenBSD code is not rewritten.

**Decision CG (2026-12-08):** tier 1 is amd64 only, so decision BP now applies to one architecture. What brings arm64 and riscv64 back is in plan 01, "Cuts".

**Decisions of 2026-12-09:** decision BP applies to protections that ship, and debug and test tooling may land on amd64 first (EJ). The install and recovery kernel is built with the full hardening flags (EK). Hardening items with no decision behind them get a row or are struck; which are kept is open (EM).

**Open: zero-initialised stack variables (decision EM; options written on 2026-12-09).** No `-ftrivial-auto-var-init` is set in `share/mk` or in the kernel's makefiles; the compiler in the tree has the option (`gnu/llvm/clang/include/clang/Options/Options.td`). Options, recommended first.
1. **Kept, for the kernel and for base:** `-ftrivial-auto-var-init=zero` in the build's defaults, asserted by this plan's scripted check, the install kernel included (EK). For: a compiler option and no code of ours; it closes leaks and uses of uninitialised stack memory in the kernel and in every base program. Against: a difference in the build's defaults to carry; the cost in speed, and in the size of the install kernel, has not been measured; the sanitizer kernel must be built without it, or it hides the reads that kernel exists to find.
2. **The kernel only.** For: the smallest change for the largest gain. Against: base programs stay as upstream builds them.
3. **Struck.** For: BO as written. Against: gives up the cheapest of the four items.

**Open: the mitigations that Rust components carry (decisions EM and W; options written on 2026-12-09).** The compiler from ports has not been checked. Options, recommended first.
1. **Measured first, then a row.** This plan's scripted check is run on a Rust program built by the pinned compiler from ports. The row then requires what the check shows, and lists as a recorded gap whatever C code in base has that Rust lacks. No Rust component is promoted before that. For: the claim is a test result, and the gap can be seen. Against: Rust code may ship with less than the C beside it.
2. **Parity: a Rust component carries every mitigation that C in base carries, or it is written in C.** For: no component is weaker than its neighbours. Against: it may need patches to the compiler, or rule Rust out and so reverse W; which, is unknown until the measurement of option 1 is made.
3. **Struck: nothing is stated.** For: nothing to check. Against: nobody knows what a Rust component carries.
