# OpenBSD lessons (sampled)

Method: GitHub commit search on `openbsd/src` by security keyword (retrieved 2026-11-29). Short hashes are from that mirror.
Limitations: the GitHub mirror has **no PRs/issues** (issues disabled), so OpenBSD discussion lives on the mailing lists (tech@, bugs@, misc@, source-changes@; archives at marc.info / mail-archive). Direct mailing-list and errata-page access failed in this environment. A small follow-up using indexed archive excerpts and verified upstream commits is in [openbsd-mailing-list-lessons.md](openbsd-mailing-list-lessons.md); full threads and broader research remain outstanding. Keyword search is a sample, not exhaustive.

## Bug class -> historical fix -> what we adopt

| Bug class | Evidence | Mitigation we adopt |
|---|---|---|
| Kernel stack/info leak via ioctl | ad2a2155b4 (veb SIOCBRDGRTS leaked kernel stack), df56bb94ae (SIOCGIFDATA leaked 4 bytes) | Zero-init all copyout structs; static analysis/lint for padding; stack zeroing (`-ftrivial-auto-var-init=zero`); fuzz ioctls |
| Use-after-free | 4112720b94 (filt_procattach), 97dd84951f | Refcounting, poisoning on free, guard/quarantine; kernel malloc junking; syzkaller |
| Double free | 18057e8141 (fts_read), fb6f1f1eed (vmd virtio-net), b6ebd0a540 (rpki-client) | Hardened malloc (free-checks, canaries); ownership discipline in new code |
| Integer overflow | 5e59bc2ab7 (udp_output endless loop 32-bit), 7293e1396a | `reallocarray`, checked arithmetic helpers, `-ftrapv`-style traps in sensitive parsers |
| Out-of-bounds from untrusted device data | 290dd3e1fd (USB HID empty response) | Treat device input as hostile; length-validate; IOMMU-confine devices; fuzz drivers |
| Out-of-bounds in privsep boundary | a4d3ad7540 (check parameters from privileged process), 6ad7cb2bdf (npppd ifname check broken) | Strict validation on every privsep message; test negative cases |
| Uninitialized memory | fa937058ef (m_len after MGET), d1628cb0d6 (pf ioctl off-by-one) | Auto-init, MGET zeroing, ioctl bounds tests |
| Races / TOCTOU | e1f9ad8a0f (fd refcount race), 14b5478676 (pw_equal) | Lock-order checking (witness), TSan-style kernel testing, reference counts |
| IP fragment handling | 435e5e6ea1, 18f61d6159, a06b8c1337 (reassembly in right rdomain), 8a942bf3b7 (bound DTLS buffering) | Hard limits on reassembly state, per-rdomain isolation, resource caps |
| Privsep monitor weaknesses | 71c3cc0dfd (enforce algorithms in monitor), f6bee6d5a2 (path generation '..') | Monitor is the policy enforcer; path canonicalization |
| Mitigation maintenance | a909ce865e (retguard powerpc for new LLVM), 360f60ecdf (neuter preserve_most) | Own the toolchain; CI check that mitigations survive compiler upgrades |

## Mitigation timeline (from commit history)
- 2012: SMEP (5146392b32), SMAP (ab8e1d1048). 2016: W^X enforced (205b954d16). 2020: Load-Value-Injection defense (67ca69ecac). 2023-24: syscall pinning / msyscall (bceaf7c2a8, 861ef8390b). 2024+: `-fzero-call-used-regs` (03eca72d1e). retguard across arches (15572fcf8c).
- Active areas: pledge/unveil tightening (41b240397b: unveil+chroot hole; 75aeab2820 unveil resource bound), ongoing drm/amdgpu hardening from bad firmware/VBIOS tables.

## TODO passes (need network access to non-GitHub hosts)
1. Errata pages (openbsd.org/errata*.html): classify every errata by class.
2. Expand the sampled mailing-list pass: tech@ (pledge/unveil design, KARL, W^X debates), bugs@, misc@ security discussions, openssh-unix-dev; verify full threads and fixes.
3. `git log --grep` on a full clone for: "security", "CVE", "reachable", "privsep", "pledge".
