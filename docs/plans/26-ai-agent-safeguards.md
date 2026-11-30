# 26 AI-agent safeguards
**Assumption:** any AI agent may be malicious in ways we can't audit or fully prevent, and can operate the machine exactly like an end user (keyboard, mouse, terminal, GUI, network, the user's files/credentials). We try to block every intrusion method anyway, and design so that compromise of the "user" is not compromise of the system.
**Core idea:** separate user identity from narrowly scoped, independently approved authority. Treat these controls as a design to implement and validate, not existing OpenBSD functionality.

**Rollout (decision E, as amended):** the counted broker is built in userland on existing pledge and unveil. Three pieces are kernel work by decision: the cell label (S), resource accounting on the cell tree (T) and load-time verification (K). Beyond those, add kernel enforcement only for an access path that is shown to bypass the broker, and record each such path as a test.

## Controls
1. **Trusted approval.** Privileged actions (policy, auth or network changes, key use, disk and device operations) need an independent trusted path showing the exact operation, targets and count. A FIDO2 touch or hardware-origin input is only a signal, not proof of intent; neither prevents a manipulated human from approving. Fail closed if a trustworthy channel is unavailable. Never widen an existing process's pledge.
2. **Input provenance.** Investigate tagging input events hardware vs synthetic and rejecting synthetic events at trusted prompts. Virtual input devices need elevation. Device spoofing, compromised firmware and manipulated humans remain threats: USB allowlisting and event origin alone cannot prove humanity.
3. **Confined sessions.** Session shells start pledged/unveiled. Elevated work uses a separate restricted worker, not a widened agent session. Cover shared-authority sessions by default: classification of an agent is not a reliable security boundary.
4. **Agent class.** The cell label (decision S below): inherited by children, not removable by the process. It is a boundary for what runs inside a cell, not a way to detect all agents. Default deny: persistence locations (cron, rc.local, login hooks, shell rc, authorized_keys, autostart), credential stores/agents, ptrace/debug of others, /dev/mem, raw/bpf sockets, mounts, sysctl writes, other sessions' windows/keystrokes/screens, firmware/device control, writes outside an unveil'd workspace, exec of setuid.
5. **Irreversibility guards.** Destructive operations outside workspace need presence; automatic append-only snapshots of workspace; immutable system areas.
6. **Network.** Default-deny egress in an isolated routing domain; allowlist destinations and ports; DNS logging; rate limits; no inbound. Per-label pf enforcement is proposed new work: upstream pf's user matching is limited to TCP/UDP and uses the socket's creation-time credentials (plan 10).
7. **Audit.** Tamper-evident remote log of exec/file/credential/net events with process lineage and agent label; anomaly alerts (burst, credential probing, persistence attempts).
8. **Secrets hygiene.** No ambient credentials: agent/keychain gated per use; secrets not in env/argv/history; clipboard & screen scoped per trust domain.
9. **Content-never-escalates.** Documents, mail, web, man pages, and tool output are data; nothing auto-executes; UI shows origin; prompt-injection resistant: no text can approve an action.
10. **Resource limits & kill switch.** login.conf class + rdomain for agent class; hardware-key-triggered freeze/kill of all agent-labelled processes.
11. **Isolation.** Every agent runs in a cell; on amd64 bare metal a VM wraps the cell (decisions S and V below). No access to the human's session or credentials, and only explicit workspace sharing. A VM is defense in depth, not a substitute for the broker.

## Counted authorization for risky work

OpenBSD [`pledge(2)`](https://man.openbsd.org/pledge.2) limits operation classes, not the number of times a command or operation can run. Promises can only decrease. With `exec` but without configured `execpromises`, a new program may start without pledge. Therefore use pledge to restrict each broker/worker and design a **new counted authorization mechanism** alongside it. Do not claim pledge itself counts invocations or allows widening.

1. **Request and approval.** The agent requests one typed operation, exact targets/arguments and a positive maximum number of attempts. The trusted interface shows these, identity, side effects, privileges and expiry. The user can deny or approve a smaller count, never more than requested. Approvals are specific, short-lived, revocable and non-transferable to unrelated jobs.
2. **Binding.** Bind the approval to the requesting session and job, operation type, exact normalized arguments, target identities and versions, worker/policy version, execution context, approved maximum and expiration. Verify actual objects at use time, not just path strings; prevent symlink, rename, executable replacement, interpreter, environment, cwd and configuration races. Fail closed if this binding cannot be enforced. Reapproval is needed for any change.
3. **Trusted shared counter.** A separately protected broker or new kernel mechanism owns an unforgeable authorization and one shared budget across all threads, forks and descendants. Atomically and durably reserve one attempt *before* each dispatch; denied, failed, timed-out, cancelled and uncertain attempts are not refunded. If validation or safe reservation fails, dispatch nothing. Expiry, revocation, exhaustion, crash/restart uncertainty or loss of the audit/budget store deny further dispatch; invalidate outstanding approvals on reboot unless durable anti-replay semantics are proven.
4. **Execution.** Only a fixed, reviewed worker for that typed operation may hold the required privilege. The agent never receives root, a general shell, reusable authentication, or the broker's authority. Apply the smallest pledge and locked unveil compatible with the worker, close unneeded inherited file descriptors and sockets, sanitize environment and explicitly set `execpromises` if exec is necessary. For each sensitive effect, route through the same broker or kernel enforcement and consume its budget; the worker must not be able to perform that effect through an unmediated path.
5. **Command-count boundary.** Where an approved command is supported, enforce the approved maximum on its launches, including recursive or descendant invocations, as well as a separate count on each mediated sensitive effect. Counting launches alone does not bound actions inside a command: a shell, script, interpreter or general-purpose privileged program can loop, fork, invoke other programs or perform many side effects in one launch. Do not authorize such a command as a counted privileged operation unless every sensitive effect is independently mediated and counted. Otherwise reject it and offer a narrower typed operation; never describe launch-counting as effect-counting.
6. **Audit and lifecycle.** Record request, approved count and binding, each consumed attempt and result, denial, revocation and expiry without recording secrets. Audit is evidence, not enforcement. Allow the human to revoke and stop future attempts; interrupt running work only where safely supported.

This design limits only operations for which every access path is controlled. An agent acting as an unrestricted human user, an unmediated external service, a compromised broker/kernel, or a deceived approver can still defeat the intended boundary.

## Known limits
An agent inside a permitted session can do whatever that session allows, and may social-engineer the human into approving. A trusted display and action-bound authentication reduce ambiguity, not deception; hardware-origin input is not proof of a human decision. Avoid "always allow" and rate-limit approvals.

## Tests
Red-team harness in CI: scripted adversaries attempting persistence, escalation, exfil, UI spoofing, synthetic-input approval, prompt injection through content, credential theft, kill-switch evasion and log tampering. For requested N and approved M (0 < M <= N), test M attempts dispatch and M+1 is denied; test multiple concurrent processes, fork/exec, token copying/replay, malformed and changed arguments/targets, path replacement, inherited descriptors/sockets, shell loops, expired/revoked approvals, worker errors, crash/restart at each reservation boundary, broker/store unavailability and exhausted budgets. Ensure no attempt is dispatched when authorization or durable reservation fails.

## Ripples
02 kernel (input tagging, labels), 03 pledge (label-aware), 10 pf, 13 ssh-agent, 16 devices, 19 GUI, 20 auth, 21 audit.

## Open questions
Which typed operations can be fully mediated initially; durable atomic storage and crash recovery for the broker's counters; accessible input for approvals; executable and dependency identity binding; safe interruption of running operations; the policy language for the signed standing policy.

## Findings behind decisions Q to V (2026-11-30)
- **`unveil` does not survive exec** (`sys/kern/kern_exec.c`, `unveil_destroy`), so a launcher cannot file-confine an unmodified agent tool; a pledge ceiling set through `execpromises` does persist. Resolved by the cell label (S).
- **Text-only tier 1 had no trusted approval display.** Resolved by the approval paths (Q); prior art in the [isolation survey, section 4](../research/agent-isolation-survey.md).
- **vmm is amd64-only.** Resolved by V: the cell is the floor everywhere.
- **Other projects:** every surveyed coding-agent sandbox routes egress through a host proxy with a domain allow-list, and several substitute credentials outside the sandbox. Omarchy, the most visible "agentic" distribution, runs agents with approvals off and no OS boundary; its users filed prompt-injection paths through system data fed to agents ([distribution survey](../research/agentic-distro-survey.md)). Reflected in the default cell policy (R).

## Approval paths (decision Q, 2026-11-30)
The default is fixed; two more are offered at initial setup and can be changed after install. Changing the approval path is itself a privileged operation that must be approved through the path currently in force.
1. **Default: signed standing policy plus a separate approval session.** A policy file signed offline states what cells may do without asking. Any other request goes to a broker-only SSH endpoint that no cell's user ID or routing domain can reach. The human approves by signing the request digest with a FIDO2 key that requires a PIN and a touch each time (decision AJ, plan 23); the signature is stored in the audit log. Limits: the key displays nothing, so trust rests on the machine the human connects from.
2. **Optional: reserved console screen.** One wscons screen belongs to the broker and is reached by a key sequence handled in the kernel that no process can intercept or synthesize. Physical console only.
3. **Optional: separate device that displays the request.** A phone or display token renders the operation, targets and count itself and returns a signed approval. The only path that survives a compromised client machine. Fails closed when the device cannot decode the request; it never falls back to approving an opaque hash.
With no working path, privileged requests are denied (control 1).

## Default cell policy (decision R, 2026-11-30)
Chosen as the most secure setting that still lets a coding agent work. A cell is the per-agent boundary: its own user ID, routing domain, terminal and workspace.
- **Fail closed.** If any part of the cell cannot be set up, the agent does not start. There is no unsandboxed fallback.
- **Identity.** One user ID per cell from a reserved range; never root; no doas rule, no `persist` or `nopass`, ever. Own pseudo-terminal; inherited descriptors closed; a pledge ceiling set through `execpromises` that excludes mounting, raw sockets, bpf, time setting and device control.
- **Files, read.** Deny by default. The cell sees its workspace and a read-only system runtime, not other users' homes, other cells, or credential stores.
- **Files, write and execute.** `/home` stays `noexec,nosuid,nodev`. All workspaces are on one dedicated filesystem made at install, mounted to allow exec but `nosuid,nodev` and never `wxallowed`; each cell gets a directory owned by its user ID and a per-user disk quota (decision AB). A filesystem per cell is not possible because securelevel 2 makes raw disks read-only after boot. Writable-and-executable memory is available only to packaged runtimes installed on a mount that cells cannot write; that mount is absent until an administrator installs such a runtime.
- **Files that run outside the cell.** Git hooks and git config, shell start-up files, editor and IDE task files, agent configuration and continuous-integration definitions are not writable by the cell, even inside the workspace. Changing them is a cross-boundary request. The human does not execute workspace content from their own session.
- **Network.** No route except to the egress proxy. No DNS, UDP, ICMP or inbound. The allow-list is empty until a destination preset is chosen for the cell (a model API, a package mirror). The proxy matches host and, where it holds a credential, path and method; destinations broad enough to carry data out (code hosting, paste sites) are limited to named repositories or paths.
- **Secrets.** Never inside the cell. The agent holds a placeholder; the proxy substitutes the real credential after the request has left the cell.
- **Agent autonomy.** The agent's own permission prompts may be off inside the cell. The human is asked only when a request crosses the cell boundary.
- **System data.** Nothing on the system starts an agent or adds text to an agent's prompt automatically: not crash reports, logs or notifications. Data handed to an agent on request is marked as data with its origin.
- **Software.** Agent tools come from the signed package sets, with self-update disabled. Removing a tool survives updates. Installing one always needs approval.
- **Resources.** Every cell has caps, and all cells together have a cap below the machine total, set at install (plan 04).
- **Recovery and audit.** Snapshots on a timer and before each cross-boundary operation (plan 07). Audit on by default.

## Isolation mechanism (decision S, 2026-11-30)
The cell boundary is a **minimal cell label built from OpenBSD's own parts, with no root inside**. FreeBSD jails are not ported ([reasons](../research/jails-exploration.md)).
- **Kernel change:** one cell identifier on the process, inherited across fork and exec, never removable or changeable by the process. This is the first planned kernel change and the exception to decision E, made because `unveil` does not survive exec.
- **Enforced on the label:** process visibility, signals and debugging stop at the cell; descriptors do not cross a cell boundary except through the broker; file confinement persists across exec; pf and resource accounting can match a cell.
- **Reused as is:** chroot, routing domains, a per-cell user ID, and the pledge ceiling. A pledged process already cannot receive a directory descriptor (`pledge_recvfd`).
- **No root inside a cell, and no mounting.** OpenBSD's 264 root checks are therefore untouched. Anything that needs root goes to the broker as a typed request.
- **Global namespaces** are separated per cell or denied: System V IPC, POSIX shared memory, pseudo-terminals, sysctl, routing, device nodes.
- **Nesting:** a cell may create child cells for sub-agents, bounded in depth and number, each with no more than its parent. Destroying a cell kills everything in it and in its children.
- **VM around the cell (decision V):** on amd64 bare metal the cell runs inside a vmd guest by default. Elsewhere the cell alone is the boundary. The system reports which level a cell has, and a policy may require the VM level; if it is required and unavailable, the agent does not start. In a cloud, use one nouveauBSD instance per trust group so the provider's hypervisor is the boundary. No arm64 hypervisor work is planned now; upstream OpenBSD has only groundwork for it.
**Tests:** escape attempts for each rule above, taken from the FreeBSD jail advisory history; exec chains; descriptor passing in both directions; kill-all under fork pressure; both address families and every protocol on the network checks.

## How work leaves a cell (decision AQ, 2026-11-30)
An agent's work leaves a cell only as a reviewed export through the broker.
- **Form:** a patch series or a git bundle, never the working directory itself. The agent's repository carries configuration and hooks that can run commands in whoever opens it, so the human's session never opens it.
- **Review:** the human reads the diff in a viewer that shows control characters and terminal escape sequences inert, then applies it to their own repository. Each export, with its digest and the approval, goes in the audit log.
- **Running and testing** the result happens in another cell, not in the human's session (decision R).
- **Working alongside an agent:** the human may attach to a cell's terminal. Output from the cell is filtered the same way, and the human's own credentials are never typed there.
- For a VM cell this is the only way out of the disk image (decision AE).
Rejected: a read-only mount of the workspace in the human's session, because the human's own tools would parse hostile files; and pushing straight to a git host for review there, which depends on an outside service and on its automation not running agent-written code. The second may return later as a policy preset.
New code this needs: the export tool, the bundle checker and the diff viewer, all in the trusted base. Open: how large changes are reviewed when a diff is too long to read.
