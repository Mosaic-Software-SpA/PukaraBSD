# NetBSD lessons (sampled)

Source: GitHub `NetBSD/src` tree and commit search (2026-11-29). NetBSD bugs live in GNATS (gnats.netbsd.org) and mailing lists (tech-kern@, tech-security@, port-*), not GitHub PRs; those passes are TODO (blocked DNS in sandbox).

## Hardware breadth: `sys/arch` ports
aarch64 acorn32 algor alpha amd64 amiga amigappc arc arm atari bebox cats cesfic cobalt dreamcast emips epoc32 evbarm evbcf evbmips evbppc evbsh3 evbsh5 ews4800mips hb68k hp300 hpc* hppa i386 ia64 ibmnws iyonix landisk luna68k m68k mac68k macppc mips mipsco mmeye mvme68k mvmeppc netwinder news68k newsmips next68k ofppc or1k playstation2 pmax powerpc prep riscv rs6000 sandpoint sbmips sgimips sh3 sh5 shark sparc sparc64 sun2 sun3 sun68k usermode vax virt68k x68k x86 xen zaurus

Compatibility strategy: take architecture-neutral machinery (autoconf, bus_space/bus_dma, rump, evbarm/virt device-tree style board support) rather than all ports. Tier ports by whether they support our mandatory mitigations (W^X, ASLR, NX, stack protector, MMU isolation). Ports lacking them are Tier 3 "unsupported-secure" (not shipped, or flagged insecure). Prioritize: amd64, arm64 (aarch64/evbarm), riscv64, then others on demand.

## Security features worth borrowing/contrasting
- PaX MPROTECT/ASLR (8b9bb75944, 6428ffc621: enabled by default in 2025) - validates W^X direction; we already enforce stricter W^X.
- KASLR on amd64 (4779aae952, b72296cd2e). OpenBSD KARL relinks kernel at boot; we keep KARL and add KASLR.
- Veriexec (58c21bb32b): kernel file-hash verification; idea to combine with signed binaries (ideas.md).
- rump kernels (015c4c27c3...): run drivers/filesystems in userspace - strong isolation candidate for untrusted filesystems and USB storage (suggestion S7).
- kmem(9) leak/cleanup fixes (5e5d8e0a7d, dae465784d): confirms resource-lifetime bugs are common in kernel subsystems.

## Lessons
- Breadth costs audit surface; every ported driver is attack surface -> tiering and IOMMU confinement.
- Drivers from new silicon often parse device-supplied tables (see OpenBSD drm/amd fixes) -> treat as hostile.
