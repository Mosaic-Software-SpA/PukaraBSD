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

## Scope of tier 1 (decision AS)
Tier 1 is the agent host (decision CA): headless, text console and serial only. Staff desktops are a separate role with its own plan (decision G). Until that plan starts, people use their present computers, which approve agents' requests and are therefore in scope as the approving side: an attacker who controls a person's present computer can approve what that person can approve. Agents therefore reach remote models only, through the egress proxy; there is no local inference.
- **The model provider is a party to every agent session.** It receives whatever an agent sends: prompts, file contents, command output. It is outside our control. What may be sent to it is a matter for the cell's policy ([plan 26](docs/plans/26-ai-agent-safeguards.md)), and a workspace that must not leave the machine cannot be given to an agent in tier 1.
- **Model output is untrusted input,** like anything else an agent produces.

## Out of scope (for now)
Nation-state hardware implants, side channels beyond published mitigations (tracked in ideas.md). Graphics and desktop until phase 2. Local model inference, on CPU or GPU.
