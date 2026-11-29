# 18 Virtualization
**Scope:** vmm/vmd, virtio, guest isolation, nested use.
**Lessons:** vmd double free in virtio-net TX (fb6f1f1eed), fd/pty leaks (2ee2f13005), path leaks (a030c3b40e).
**Decisions:** device models run privsep+pledge+unveil in separate unprivileged processes; no shared clipboard/dirs by default; VM images treated as hostile input; recommend VMs as the sandbox for untrusted/AI workloads (plan 26).
**Tests:** virtio fuzzing, escape tests.

**Upstream discussion:** [per-VM descriptor ownership and re-exec proposal](../research/openbsd-mailing-list-lessons.md) motivate capability lifecycle tests, descriptor inheritance audits and sandbox checks after exec; the proposal's final outcome remains unverified.
