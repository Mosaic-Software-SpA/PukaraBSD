# 02 Kernel core
**Scope:** VM, scheduler, locking, KARL/KASLR, W^X, retguard, guard pages, SMEP/SMAP/PAN/PXN, securelevel, /dev/mem lockdown.
**Upstream:** OpenBSD sys/kern, sys/uvm; NetBSD KASLR ideas (reference only, decision A).
**Lessons:** UAF/refcount races (filt_procattach, fd refcount), stack leaks via ioctl (veb, SIOCGIFDATA), uninitialized mbufs.
**Decisions:** kernel auto-init stack vars to zero; kernel heap junk/poison + quarantine; securelevel >=2 default after boot; no kernel modules/loadable code (static kernel); /dev/mem,/dev/kmem absent; suspend and hibernate disabled in tier 1 (decision AF; a search of the hibernate code found no image encryption).
**Compat:** hardware via drivers plan only; no weakening for old CPUs (ports lacking NX/SMAP tiered).
**Tests:** syzkaller, witness lock checker, ioctl fuzz, KASAN-like debug builds in CI.
**Open:** feasibility of CFI (kCFI) and shadow stacks across arches.

**Upstream cases:** [SysV shared-memory counting and reference-count tracing](../research/openbsd-mailing-list-lessons.md) motivate checked internal counts, ABI conversion tests, and concurrent lifetime tests including instrumentation.
