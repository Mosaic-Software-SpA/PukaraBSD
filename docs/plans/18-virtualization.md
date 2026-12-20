# 18 Virtualization
**Scope:** vmm/vmd, virtio, guest isolation, nested use.
**Lessons:** vmd double free in virtio-net TX (fb6f1f1eed), fd/pty leaks (2ee2f13005), kernel-path string memory leak on reload (a030c3b40e).
**Decisions:** device models run privsep+pledge+unveil in separate unprivileged processes; no shared clipboard/dirs by default; VM images treated as hostile input; on amd64 bare metal a VM wraps each agent cell by default (plan 26, decision V); vmm exists only for amd64.
**Tests:** virtio fuzzing, escape tests.

**Upstream discussion:** [per-VM descriptor ownership and re-exec proposal](../research/openbsd-mailing-list-lessons.md) motivate capability lifecycle tests, descriptor inheritance audits and sandbox checks after exec. The re-exec proposal appears to have landed as an execvp-plus-unveil change days later; see the research note.
**Workspace of a VM cell (decision AE, 2026-11-30):** `vmd` gives a guest block, network and SCSI devices, an entropy device, a serial console on a pseudo-terminal of the host, and the `vmmci` control device (shutdown, reboot, clock); there is no shared filesystem. (Corrected on 2026-12-01: this sentence first named the first three only.) The workspace lives inside the VM's disk image. Results leave the VM only as explicit exports through the broker, reviewed before they reach the human's files. No shared-filesystem device is added to vmd and NFS is not used, so the host never parses file requests from a guest.

**Decisions of 2026-12-09:** each VM's process runs in a host cell of its own and reaches the broker through a second virtual interface (DP); a running VM is snapshotted by pausing it (EU).
