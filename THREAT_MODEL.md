# Threat model

## Adversaries
1. Remote network attacker (unauthenticated).
2. Malicious/compromised local unprivileged process or user.
3. Malicious peripheral/DMA device, hostile USB/Thunderbolt/PCI endpoint, hostile firmware.
4. Supply-chain attacker (source, ports, binaries, build infra, updates).
5. Physical attacker (evil maid, stolen device, cold boot).
6. **Malicious AI agent**: assumed adversarial in ways we cannot audit; can operate the machine exactly as an end user (keyboard/mouse/terminal/GUI/network, the user's files and credentials, can read prompts/screens, can write and run code, can social-engineer the human).

## Core principles
- Default deny; least authority; minimal attack surface (fewer services, fewer setuid binaries, fewer drivers on by default).
- Assume bugs exist: mitigate bug *classes* (W^X, retguard, SMEP/SMAP, guard pages, zero-on-free, privsep, pledge/unveil).
- Security beats features, performance, and compatibility when they conflict. Compatibility is achieved by tiers/opt-in, never by weakening defaults.
- Privileged operations require an independent trusted approval path; hardware input and FIDO2 touch alone cannot prove human intent or resist a deceived human.
- Auditable, reproducible, signed.

## AI agent specifics
Because an agent equals "the user" to a naive OS, the OS must separate user identity from scoped, independently approved authority. See docs/plans/26-ai-agent-safeguards.md.
Residual risk: an agent inside a permitted session can do whatever that session is allowed, and can deceive a human. Agent labels cannot reliably identify all AI activity: shared-authority sessions must be restricted by default, not exempted merely because a process is unlabelled. Counted approvals cover only operations fully mediated by the trusted broker; they cannot limit side effects of arbitrary unrestricted commands.

## Out of scope (for now)
Nation-state hardware implants, side channels beyond published mitigations (tracked in ideas.md).
