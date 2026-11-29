# Decision log

Rule: when two or more options are viable, choose the most secure. Record rationale and the rejected options.

| ID | Decision | Rejected (less secure) | Rationale |
|----|----------|------------------------|-----------|
| D1 | Base = OpenBSD, hardware/driver breadth ported from NetBSD | NetBSD base | OpenBSD's mitigations and audit culture are deeper by default |
| D2 | Permissive licenses only in base | GPL/CDDL components | Auditability, avoids un-reviewable imports |
| D3 | Drivers are tiered; unsafe-DMA / unsigned-firmware drivers off by default | Enable everything | Compatibility via opt-in, not default exposure |
| D4 | Human-presence proof (hardware-origin input / FIDO2 touch) for privilege escalation | Password-only / scriptable prompts | Agents operate as the user |
| D5 | Sessions start confined (pledge/unveil); unconfined shell needs elevation | Unconfined login shell | Blast-radius minimization |
| D6 | Synthetic input is marked untrusted and cannot confirm prompts | Allow input injection APIs | Prevents agent self-approval |
| D7 | Bluetooth, wireless, USB storage auto-mount, and remote services off by default | On by default | Attack surface |
| D8 | Default-deny egress per user/label | Default-allow egress | Exfiltration control |
| D9 | Full-disk encryption + signed/measured boot by default | Optional | Physical adversary |
