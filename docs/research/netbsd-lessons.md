# NetBSD lessons (sampled)

Source: GitHub `NetBSD/src` tree and commit search (2026-11-29). NetBSD bugs live in GNATS (gnats.netbsd.org) and mailing lists (tech-kern@, tech-security@, port-*), not GitHub PRs; those passes are TODO (archive hosts blocked in sandbox). Cited hashes link to the commits and were re-checked against their messages on 2026-11-30.

## Hardware breadth: `sys/arch` ports
aarch64 acorn32 algor alpha amd64 amiga amigappc arc arm atari bebox cats cesfic cobalt dreamcast emips epoc32 evbarm evbcf evbmips evbppc evbsh3 evbsh5 ews4800mips hb68k hp300 hpc* hppa i386 ia64 ibmnws iyonix landisk luna68k m68k mac68k macppc mips mipsco mmeye mvme68k mvmeppc netwinder news68k newsmips next68k ofppc or1k playstation2 pmax powerpc prep riscv rs6000 sandpoint sbmips sgimips sh3 sh5 shark sparc sparc64 sun2 sun3 sun68k usermode vax virt68k x68k x86 xen zaurus

Compatibility strategy: take architecture-neutral machinery (autoconf, bus_space/bus_dma, rump, evbarm/virt device-tree style board support) rather than all ports. Tier ports by whether they support our mandatory mitigations (W^X, ASLR, NX, stack protector, MMU isolation). Ports lacking them are Tier 3 "unsupported-secure" (not shipped, or flagged insecure). Prioritize: amd64, arm64 (aarch64/evbarm), riscv64, then others on demand.

## Security features worth borrowing/contrasting
- PaX MPROTECT ([8b9bb75944](https://github.com/NetBSD/src/commit/8b9bb7594407bf5898b0e62ce6f29cbec16fbd2f) introduced it in 2006, disabled by default; [6428ffc621](https://github.com/NetBSD/src/commit/6428ffc621b7dfa92a40425dc27e6394f7702464) adds `options PAX_MPROTECT` to the macppc GENERIC kernel config in 2025). It validates the W^X direction; we enforce stricter W^X. Neither commit covers PaX ASLR, and neither establishes when MPROTECT became a default on other ports.
- KASLR on amd64 ([4779aae952](https://github.com/NetBSD/src/commit/4779aae952e46de48587295ef41b35bc8fe2e49f): installer support for the GENERIC_KASLR kernel and prekern; [b72296cd2e](https://github.com/NetBSD/src/commit/b72296cd2ed199fcd40ab886afd7557e6e054898): expose kernel addresses only when KASLR is off). OpenBSD KARL relinks kernel at boot; we keep KARL and add KASLR.
- Veriexec ([58c21bb32b](https://github.com/NetBSD/src/commit/58c21bb32bc90a954c59fd6bbfcf9079766317e3)): kernel file-hash verification; idea to combine with signed binaries (ideas.md).
- rump kernels: run drivers/filesystems in userspace - strong isolation candidate for untrusted filesystems and USB storage (suggestion S7). Maintenance cost is real: [015c4c27c3](https://github.com/NetBSD/src/commit/015c4c27c3fa03ee406da29ca64d6e51694b8ef9) fixed a total rump failure after UVM changes, and [5e5d8e0a7d](https://github.com/NetBSD/src/commit/5e5d8e0a7d54e8e35d7f6a212d53a81c6556cd0e) fixed a per-syscall lwp leak in rump_server.
- Leak fixes ([dae465784d](https://github.com/NetBSD/src/commit/dae465784db20d9dde758136bcb41d7171347de2): tulip detach leak during the malloc(9) to kmem(9) conversion; [5e5d8e0a7d](https://github.com/NetBSD/src/commit/5e5d8e0a7d54e8e35d7f6a212d53a81c6556cd0e) above) show resource-lifetime bugs in drivers and rump.

## Lessons
- Breadth costs audit surface; every ported driver is attack surface -> tiering and IOMMU confinement.
- Drivers from new silicon often parse device-supplied tables (see OpenBSD drm/amd fixes) -> treat as hostile.
