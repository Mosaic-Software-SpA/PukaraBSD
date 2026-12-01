# 02 Kernel core
**Scope:** VM, scheduler, locking, KARL/KASLR, W^X, retguard, guard pages, SMEP/SMAP/PAN/PXN, securelevel, /dev/mem lockdown.
**Upstream:** OpenBSD sys/kern, sys/uvm; NetBSD KASLR ideas (reference only, decision A).
**Lessons:** UAF/refcount races (filt_procattach, fd refcount), stack leaks via ioctl (veb, SIOCGIFDATA), uninitialized mbufs.
**Decisions:** kernel auto-init stack vars to zero; kernel heap junk/poison + quarantine; securelevel >=2 default after boot; no kernel modules/loadable code (static kernel); /dev/mem,/dev/kmem absent; suspend and hibernate disabled in tier 1 (decision AF; a search of the hibernate code found no image encryption).
**Compat:** hardware via drivers plan only; no weakening for old CPUs (ports lacking NX/SMAP tiered).
**Tests:** syzkaller, witness lock checker, ioctl fuzz, KASAN-like debug builds in CI.
**Control-flow protection (decision BO, 2026-12-01: option 1).** What the tree does at `5da2b32c6c`, with clang 22.1.6 in base: the amd64 kernel is built with `-fcf-protection=branch` (indirect-branch tracking) and turns it on in `sys/arch/amd64/amd64/cpu.c`, without a shadow stack; the arm64 kernel is built with `-mbranch-protection=bti`, which is branch-target identification without pointer authentication; return addresses are protected by retguard. Nothing under `sys` or `share/mk` uses kCFI. The compiler's generic code lists a kCFI sanitizer; whether it works for an OpenBSD kernel was not tried.
1. **Ship what OpenBSD ships, and measure kCFI on the debug kernel before deciding.** Once the sanitizer kernel of step 3 in the order of work exists, build it with kCFI and count the indirect calls whose types do not match. Decide with that number. For: no divergence in the most sensitive code until its cost is known; the open question is feasibility, and this answers it. Against: forward-edge protection stays coarse meanwhile, since any function entry is a valid target. **Chosen.**
2. **Add kCFI to the tier-1 kernel now.** For: an indirect call reaches only functions of the matching type. Against: every mismatched function-pointer type in the kernel has to be found and changed, and again at each merge; the amount is unknown.
3. **Add hardware shadow stacks.** For: return addresses protected by the processor. Against: OpenBSD chose retguard for this; kernel and library work on each architecture; older processors lack the feature.
4. **Nothing beyond upstream, and no measurement.** For: no work. Against: the question stays open.

**Upstream cases:** [SysV shared-memory counting and reference-count tracing](../research/openbsd-mailing-list-lessons.md) motivate checked internal counts, ABI conversion tests, and concurrent lifetime tests including instrumentation.
