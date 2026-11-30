# 11 Wireless & Bluetooth
**Scope:** net80211, WPA2/WPA3, firmware, Bluetooth.
**Upstream:** OpenBSD net80211 + drivers (decision D: no NetBSD driver ports in tier 1).
**Decisions:** wireless radios off until enabled by human; Bluetooth not shipped enabled (Tier opt-in); WPA3/SAE + PMF required where hardware allows, no WEP/TKIP; firmware blobs only if hash-pinned and signature-verified; firmware runs behind IOMMU.
**Tests:** frame fuzzing (beacon/IE parsers), firmware loader negative tests.
