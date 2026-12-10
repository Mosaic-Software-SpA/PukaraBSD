# 11 Wireless & Bluetooth
**Scope:** net80211, WPA2/WPA3, firmware, Bluetooth.
**Upstream:** OpenBSD net80211 + drivers (decision D: no NetBSD driver ports in tier 1).
**Decisions:** wireless radios off until enabled by human; Bluetooth not shipped enabled (Tier opt-in); WPA3/SAE + PMF required where hardware allows, no WEP/TKIP; firmware blobs only if hash-pinned and signature-verified; firmware runs behind IOMMU.
**Tests:** frame fuzzing (beacon/IE parsers), firmware loader negative tests.

**Mobile broadband (decision FX, 2026-12-10: option 1).** FK was built as "no driver that uses `net80211`", which leaves `umb(4)`, the driver for mobile-broadband modems on USB. Options considered: 1. **it leaves the kernel too (chosen)**: a radio network path the host does not need, and one a plugged-in device could bring up beside the interfaces the firewall rules were written for; a machine whose only uplink is such a modem cannot be used. 2. **It stays**: mobile broadband remains possible; the path remains. Not built yet.

**WPA3 and Bluetooth (decision FK, 2026-12-10: option 1).** The claims of WPA3 and of Bluetooth in the line of decisions above are struck; the rest of that line now concerns the staff desktop only, since tier 1 has no radio. OpenBSD does not negotiate WPA3 (`ifconfig(8)` lists `psk`, `sha256-psk` and `802.1x`) and has no Bluetooth stack ([second audit](second-audit.md), finding 39). Options, recommended first.
1. **Tier 1 is wired: its kernel has no wireless driver, and both claims are struck. Wireless is a question for the staff desktop (plan 27), with what OpenBSD ships.** For: the agent host (CA) has no use for a radio; `net80211`, its drivers and their firmware leave the kernel of tier 1; nothing is claimed that does not exist. Against: a laptop used as an agent host has no Wi-Fi; the desktop will meet networks that accept WPA3 only and cannot join them. **Chosen.**
2. **Wireless stays in tier 1 as OpenBSD ships it, off until a person turns it on; WPA3 and Bluetooth are struck.** For: nothing is removed. Against: frame parsers and firmware in the kernel of a machine that does not need them.
3. **WPA3 is kept: its key exchange is written or ported.** For: the claim becomes true. Against: a key-exchange protocol to implement, by one maintainer, against decisions D and BO; no Bluetooth either way.
