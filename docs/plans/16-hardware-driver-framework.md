# 16 Hardware / driver framework
**Scope:** autoconf, bus_space, bus_dma, PCI/USB/Thunderbolt, firmware, hotplug.
**Upstream:** NetBSD (breadth, autoconf, bus_dma), OpenBSD drivers (audited).
**Lessons:** drivers parse device-controlled data (USB HID OOB 290dd3e1fd; drm/amd VBIOS table guards ef150448e6; double free r600 899cf70d9c).
**Decisions:** tiers: T1 audited+fuzzed on by default; T2 available opt-in; T3 unsupported. IOMMU (VT-d/AMD-Vi/SMMU) mandatory for DMA-capable devices where present; no IOMMU -> DMA devices T2 with warning. Hotplug of new device classes needs human approval (USB: allowlist by class; Thunderbolt/PCIe hotplug denied until authorized). Firmware blobs: hash-pinned, signed.
**Compat plan:** port NetBSD drivers through a mandatory review+fuzz checklist before T1.
**Tests:** per-driver fuzz harness (rump-based userspace where possible).

**Upstream report:** [umb device-supplied offset overflow](../research/openbsd-mailing-list-lessons.md) motivates checked length arithmetic and fuzzing device-controlled offsets and sizes; its final upstream disposition remains unverified.
