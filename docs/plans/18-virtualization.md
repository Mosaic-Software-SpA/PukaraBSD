# 18 Virtualization
**Scope:** vmm/vmd, virtio, guest isolation, nested use.
**Lessons:** vmd double free in virtio-net TX (fb6f1f1eed), fd/pty leaks (2ee2f13005), kernel-path string memory leak on reload (a030c3b40e).
**Decisions:** device models run privsep+pledge+unveil in separate unprivileged processes; no shared clipboard/dirs by default; VM images treated as hostile input; on amd64 bare metal a VM wraps each agent cell by default (plan 26, decision V); vmm exists only for amd64.
**Tests:** virtio fuzzing, escape tests.

**Upstream discussion:** [per-VM descriptor ownership and re-exec proposal](../research/openbsd-mailing-list-lessons.md) motivate capability lifecycle tests, descriptor inheritance audits and sandbox checks after exec. The re-exec proposal appears to have landed as an execvp-plus-unveil change days later; see the research note.
