# Decision log

Rule: when two or more options are viable, choose the most secure. Record rationale and the rejected options.

| ID | Decision | Rejected (less secure) | Rationale |
|----|----------|------------------------|-----------|
| D1 | Base = OpenBSD. Tier-1 hardware uses OpenBSD's own drivers; NetBSD is a reference and a source of selected ported pieces (revised 2026-11-30, [decisions A and D](docs/plans/README.md)) | NetBSD base; merged tree; NetBSD driver ports in tier 1 | OpenBSD's mitigations and audit culture are deeper by default |
| D2 | Permissive licenses only in base | GPL/CDDL components | Auditability, avoids un-reviewable imports |
| D3 | Drivers are tiered; unsafe-DMA / unsigned-firmware drivers off by default | Enable everything | Compatibility via opt-in, not default exposure |
| D4 | Independent trusted approval bound to the operation, target and count | Password-only / scriptable prompts | Hardware input or FIDO2 touch alone does not establish human intent |
| D5 | Sessions start confined; privileged work uses separate narrowly scoped workers | Unconfined login or elevated agent shell | Blast-radius minimization |
| D6 | Synthetic input cannot confirm trusted prompts; hardware input is not proof of intent | Treat all input as trusted | Reduces software injection risk, but not device spoofing or human manipulation |
| D7 | Bluetooth, wireless, USB storage auto-mount, and remote services off by default | On by default | Attack surface |
| D8 | Default-deny egress per user/label | Default-allow egress | Exfiltration control |
| D9 | Full-disk encryption + signed/measured boot by default | Optional | Physical adversary |
| D10 | Use a separate, fail-closed counted-authorization broker with pledged workers | Treat pledge promises or doas authentication as a usage counter | OpenBSD pledge has no counter and cannot regain revoked promises; each operation must be mediated |
