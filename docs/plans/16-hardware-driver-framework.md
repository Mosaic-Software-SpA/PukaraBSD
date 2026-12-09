# 16 Hardware / driver framework
**Scope:** autoconf, bus_space, bus_dma, PCI/USB/Thunderbolt, firmware, hotplug.
**Upstream:** OpenBSD drivers and autoconf (decision A). NetBSD is a reference for breadth only.
**Lessons:** drivers parse device-controlled data (USB HID OOB 290dd3e1fd; drm/amd VBIOS table guards ef150448e6; double free r600 899cf70d9c).
**Decisions:** tiers: T1 audited+fuzzed on by default; T2 available opt-in; T3 unsupported. IOMMU (VT-d/AMD-Vi/SMMU) mandatory for DMA-capable devices where present; no IOMMU -> DMA devices T2 with warning. Hotplug of new device classes needs human approval (USB: allowlist by class; Thunderbolt/PCIe hotplug denied until authorized). Firmware blobs: hash-pinned, signed.
**Graphics (decided 2026-11-30):** GPU drivers (the imported Linux DRM code: inteldrm, radeondrm, amdgpu) are out of tier 1 and not built into the default kernel. Tier 1 is headless or text console only, using the firmware framebuffer (efifb/simplefb) or VGA text and serial. Graphics and desktop are a second phase with their own plan. Reason: DRM is about 6.8 M of OpenBSD's 10.0 M kernel lines and the largest source of bug-class commits ([scope survey](../research/scope-survey.md)).
**Compat plan (decision D):** T1 is OpenBSD's own drivers on a short supported-hardware list. A driver ported from NetBSD goes through the review+fuzz checklist and can be T2 at most, because nobody upstream maintains the port.
**Tests:** per-driver userspace fuzz harness for parsing code, syzkaller for the syscall side, and later emulated hostile devices (plan 22, decision I).

**Upstream report:** [umb device-supplied offset overflow](../research/openbsd-mailing-list-lessons.md) motivates checked length arithmetic and fuzzing device-controlled offsets and sizes. Upstream widened the arithmetic in 2025; see the research note for the commits and the remaining caveat.
**IOMMU on amd64 (decision AC, 2026-11-30):** OpenBSD's `acpidmar` driver was added in 2020 "(disabled)" and is still `disable` in `GENERIC`; the arm64 `smmu` driver is enabled. Enabling and validating `acpidmar` on the supported-hardware list is a tier-1 gate. First step: find out from the upstream history and lists why it stays off. Until it is validated on a machine, the existing rule applies there: DMA-capable devices are tier 2 with a warning.

**Decision EL (2026-12-09):** without a working IOMMU, externally reachable DMA is off in tier 1 with no opt-in; internal devices are a recorded exception to D3 until decision AC is done (second audit, finding 38, option 1).
