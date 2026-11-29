# 26 AI-agent safeguards
**Assumption:** any AI agent may be malicious in ways we can't audit or fully prevent, and can operate the machine exactly like an end user (keyboard, mouse, terminal, GUI, network, the user's files/credentials). We try to block every intrusion method anyway, and design so that compromise of the "user" is not compromise of the system.
**Core idea:** separate *user identity* from *human presence*.

## Controls
1. **Human-presence proof.** Privileged actions (doas/elevation, policy/pf/sshd/auth changes, key use, unveil/pledge widening, disk/partition ops, firmware/driver enable, device authorization) require: FIDO2 touch or a trusted-path prompt (secure attention key handled by the kernel, rendered by a kernel/compositor-owned surface that clients cannot draw over or read).
2. **Input provenance.** Kernel tags each input event hardware vs synthetic (wsmux/uhid/virtual devices/X-class injection). Synthetic events can never satisfy (1). Virtual input devices need elevation to create and are labeled untrusted. Native USB devices that act as keyboards (BadUSB) are allowlisted by device authorization (plan 16).
3. **Confined sessions.** Session shells start pledged/unveiled; unconfined needs elevation with timeout and audit.
4. **Agent class.** A process label (`agent`) inherited by children, assignable only by human-presence action and not removable by the process. Default deny: persistence locations (cron, rc.local, login hooks, shell rc, authorized_keys, autostart), credential stores/agents, ptrace/debug of others, /dev/mem, raw/bpf sockets, mounts, sysctl writes, other sessions' windows/keystrokes/screens, firmware/device control, writes outside an unveil'd workspace, exec of setuid.
5. **Irreversibility guards.** Destructive operations outside workspace need presence; automatic append-only snapshots of workspace; immutable system areas.
6. **Network.** Per-label default-deny egress (pf); allowlist domains/ports; DNS logging; rate limits; no inbound.
7. **Audit.** Tamper-evident remote log of exec/file/credential/net events with process lineage and agent label; anomaly alerts (burst, credential probing, persistence attempts).
8. **Secrets hygiene.** No ambient credentials: agent/keychain gated per use; secrets not in env/argv/history; clipboard & screen scoped per trust domain.
9. **Content-never-escalates.** Documents, mail, web, man pages, and tool output are data; nothing auto-executes; UI shows origin; prompt-injection resistant: no text can approve an action.
10. **Resource limits & kill switch.** login.conf class + rdomain for agent class; hardware-key-triggered freeze/kill of all agent-labelled processes.
11. **Stronger isolation option.** Run agents in a dedicated VM (plan 18) or separate user+rdomain with no access to the human's session (most secure option preferred where feasible).

## Known limits
An agent inside a permitted session can do whatever that session allows, and may social-engineer the human into approving. Mitigations: minimal default authority, clear trusted-path prompts describing the exact action, delay+rate limits on approvals, and approval-fatigue controls (no "always allow").

## Tests
Red-team harness in CI: scripted adversaries attempting persistence, escalation, exfil, UI spoofing, synthetic-input approval, prompt injection through content, credential theft, kill-switch evasion, log tampering.

## Ripples
02 kernel (input tagging, labels), 03 pledge (label-aware), 10 pf, 13 ssh-agent, 16 devices, 19 GUI, 20 auth, 21 audit.

## Open questions
Label inheritance across exec of setuid-less helpers; trusted-path on headless/SSH; accessibility tools needing synthetic input (need hardware-attested assistive devices path).
