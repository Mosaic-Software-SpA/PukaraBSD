# Survey: how other systems isolate untrusted AI agents

Compiled 2026-11-30 by a research sub-agent and reviewed before saving. It informs plans 04, 18 and 26; it records what other systems do, not decisions for nouveauBSD.

## How to read the markers

- **[read]**: I fetched and read the primary source itself (raw file from the project's repository, or the vendor's own documentation page). The link is the URL fetched, or a commit-pinned link to a file read from a shallow clone.
- **[excerpt only]**: I saw only a search-index excerpt of the page. The page itself was blocked by the sandbox proxy. Wording and details may be imprecise; treat as leads to confirm.
- **[not verified]**: background knowledge I could not check against any source in this session.
- **[inference]**: my own conclusion from sources that were read.

Hosts that were reachable: `raw.githubusercontent.com`, GitHub git transport, `developers.openai.com`, `docs.docker.com`. Blocked (one 403 each, not retried): `code.claude.com`, `www.anthropic.com`, `learn.microsoft.com`, `support.microsoft.com`, `blogs.windows.com`, `gvisor.dev`, `docs.aws.amazon.com`, `cloud.google.com`, `man.freebsd.org`, `www.qubes-os.org`, `eur-lex.europa.eu`. GitHub REST API requests used: 1 of 10.

Repository snapshots read (default branch on 2026-11-30):

| Repo | Commit | Commit date |
|---|---|---|
| openai/codex | ed33bb35af89338536c7bbb385da6fdf9eb031c8 | 2026-11-30 |
| firecracker-microvm/firecracker | 3478dd544fcbbd55a535e573049fbfadb797b04d | 2026-11-30 |
| microsoft/mxc | df29980a3202f0c4c14cc75c0e188b5965d284fd | 2026-11-26 |
| QubesOS/qubes-doc | a3a30a8e4adf8f6882889be05bc9ae263a287b6a | 2026-11-10 |

Other files were fetched individually from `raw.githubusercontent.com` at the default branch; their commit dates are not known.

---

## 1. Agent isolation without hardware virtualization

### 1.1 Anthropic `sandbox-runtime` (srt) and Claude Code sandboxing

Source for everything marked [read] in this subsection: https://raw.githubusercontent.com/anthropic-experimental/sandbox-runtime/main/README.md

- Mechanism: native OS primitives plus proxy-based network filtering, "without requiring a container". macOS uses `sandbox-exec` with generated Seatbelt profiles; Linux uses bubblewrap. Labelled "Beta Research Preview". [read]
- Windows (alpha, new): the sandboxed process runs under a **dedicated local user account** (`srt-sandbox`), with a Windows Filtering Platform egress filter keyed on that account's SID, a write-restricted token, and explicit ACL entries on the working tree. The README says a distinct user SID "structurally closes the surrogate-spawn class of escape" (Task Scheduler, COM, BITS). [read] This is the closest published precedent for "one account per agent" in a coding-agent sandbox.
- Policy model: reads allowed by default with deny lists; writes denied by default with allow lists; network denied by default with domain allow lists. "Both filesystem and network isolation are required for effective sandboxing." [read]
- Network path: on Linux the network namespace is removed and traffic can only leave through Unix sockets bind-mounted into the sandbox that lead to HTTP and SOCKS5 proxies on the host (bridged with `socat`). On macOS the Seatbelt profile allows only one localhost port. [read]
- Linux hardening details: a seccomp filter blocks `socket(AF_UNIX)` and `io_uring_*`; a second filter refuses `unshare`/`clone` with user or mount namespace flags, `setns`, `mount`, `umount2`, `pivot_root`, and `clone3`, because every write deny is a read-only bind mount that a new user namespace could remove. The command runs in a nested user+PID+mount namespace so it cannot ptrace the unfiltered helpers. [read]
- Mandatory deny paths: shell rc files, `.gitconfig`, `.git/hooks/`, `.git/config`, `.vscode/`, `.idea/`, `.claude/commands/`, `.mcp.json` are write-blocked even inside allowed write paths. [read]
- Stated limits [read]:
  - The proxy filters by domain only and does not inspect traffic; broad domains such as `github.com` allow exfiltration; domain fronting may bypass filtering.
  - Allowing a powerful Unix socket (example given: `/var/run/docker.sock`) grants host access.
  - Broad write permissions (directories on `$PATH`, shell config) enable escalation.
  - `enableWeakerNestedSandbox` (for running inside Docker without privileged namespaces) "considerably weakens security".
  - The seccomp filter does not stop use of Unix socket descriptors inherited or passed via `SCM_RIGHTS`.
  - Nested user namespaces are refused, so Chromium's sandbox, rootless podman, and nested bubblewrap fail inside it.
  - Ubuntu 24.04+ restricts unprivileged user namespaces through AppArmor; the sandbox needs that relaxed or a profile.
  - On Windows, the network filter does not follow a thread that assumes another token before creating a socket, nor traffic a system service carries for the process.
  - macOS `allowAppleEvents` lets a sandboxed command launch applications that then run outside the sandbox.
- Claude Code product docs: the sandboxed Bash tool uses Seatbelt on macOS and bubblewrap on Linux and WSL2; WSL1 unsupported; by default, if the sandbox cannot start, commands run **unsandboxed** unless `sandbox.failIfUnavailable` is set; new domains prompt the user. https://code.claude.com/docs/en/sandboxing [excerpt only]
- Anthropic engineering post "Beyond permission prompts" (Oct 2025) reports sandboxing cut permission prompts by 84% in internal use. https://www.anthropic.com/engineering/claude-code-sandboxing [excerpt only]
- Anthropic engineering post "How we contain Claude across products" (covered by Simon Willison on 2026-05-30): three patterns, one per product: claude.ai runs code in a gVisor container; Claude Code uses Seatbelt/bubblewrap locally; Cowork runs a full VM (Apple Virtualization framework on macOS, HCS on Windows). The excerpt says the custom proxy was the component that failed in their most serious incident, while gVisor and seccomp were judged mature. https://anthropic.com/engineering/how-we-contain-claude and https://simonwillison.net/2026/May/30/how-we-contain-claude/ [excerpt only]
- Claude Agent SDK secure-deployment docs: note that process sandboxes share the host kernel so a kernel vulnerability could allow escape. https://code.claude.com/docs/en/agent-sdk/secure-deployment.md [excerpt only]

### 1.2 OpenAI Codex CLI sandbox

Correction to the premise: Codex on Linux no longer defaults to Landlock.

- "Linux uses bwrap plus seccomp by default." "macOS uses Seatbelt policies and runs commands using sandbox-exec." "Windows supports MXC, with elevated and unelevated as legacy fallbacks." WSL1 support ended at Codex 0.115 when "the Linux sandbox moved to bwrap". https://developers.openai.com/codex/agent-approvals-security [read]
- The Linux helper "uses bubblewrap for filesystem and namespace isolation, and seccomp for syscall filtering"; it "retains the legacy Landlock filesystem implementation". The legacy Landlock option "is rejected for these policies because it cannot isolate app-server Unix sockets." https://github.com/openai/codex/blob/ed33bb35af89338536c7bbb385da6fdf9eb031c8/codex-rs/linux-sandbox/README.md [read]
- Details from the same README [read]: filesystem read-only by default (`--ro-bind / /`), writable roots layered on top, `.git` and `.codex` under writable roots re-applied read-only; `--unshare-user`, `--unshare-pid`, and `--unshare-net` when network is restricted; `PR_SET_NO_NEW_PRIVS` plus seccomp; all filter modes block `io_uring`; in managed proxy mode a TCP-to-Unix-socket bridge reaches only configured proxy endpoints and new `AF_UNIX` sockets are blocked.
- Stated limits [read]: with inherited PID namespace, sandboxed commands can signal other same-UID processes including the executor; inside Docker the sandbox may not work, and the docs then tell users to rely on the container and run with `--sandbox danger-full-access`; a dev container "do[es] not prevent every" attack, since a malicious project can exfiltrate anything available inside it. Prompt injection "can cause the agent to fetch and follow untrusted instructions." https://developers.openai.com/codex/agent-approvals-security
- Sandbox and approvals are separate controls: "The sandbox defines technical boundaries. The approval policy decides when the agent must stop and ask before crossing them." Bubblewrap needs unprivileged user namespaces; Ubuntu 24.04 needs an AppArmor profile. https://developers.openai.com/codex/sandboxing [read]
- An "auto-review" page exists (model-based approval of eligible requests, "Approve for me"); I did not read it. https://developers.openai.com/codex/sandboxing/auto-review [link seen on a page I read; content not read]
- macOS Seatbelt profiles are in the repository: https://github.com/openai/codex/tree/ed33bb35af89338536c7bbb385da6fdf9eb031c8/codex-rs/sandboxing/src (files `seatbelt_base_policy.sbpl`, `seatbelt_network_policy.sbpl`). [file names read; profile contents not reviewed]

### 1.3 gVisor

- Goal: "provide additional defense against the exploitation of kernel bugs by untrusted userspace code". Two principles: the application's system calls are intercepted and implemented by the Sentry (a user-space kernel), and the host system API available to the Sentry itself is minimized. File access goes through a separate Gofer process. https://raw.githubusercontent.com/google/gvisor/master/g3doc/architecture_guide/security.md [read]
- Platforms: `systrap` (default since mid-2023) uses seccomp `SECCOMP_RET_TRAP` to deliver `SIGSYS` and hand control to the Sentry; it "is a better choice when running inside a VM, or on a machine without virtualization support." The KVM platform is best on bare metal. `ptrace` "can run anywhere that ptrace works (even VMs without nested virtualization)" but "is no longer supported and is expected to eventually be removed". https://raw.githubusercontent.com/google/gvisor/master/g3doc/architecture_guide/platforms.md [read]
- systrap mechanism: https://raw.githubusercontent.com/google/gvisor/master/pkg/sentry/platform/systrap/README.md [read]
- Architectures: "gVisor builds on x86_64 and ARM64." https://raw.githubusercontent.com/google/gvisor/master/README.md [read]
- Stated limits [read, security.md]: "A sandbox is not a substitute for a secure architecture"; hardware side channels are out of scope beyond host mitigations; indirect host interaction remains (a Sentry read can become a host read). Performance cost on system-call-heavy work is noted in platforms.md.
- [inference] gVisor is Linux-specific twice over: it emulates the Linux system call interface and depends on Linux host features (seccomp trap, KVM). It is a design reference for an OpenBSD fork, not something that can be adopted.

### 1.4 FreeBSD Capsicum and jails

- Capsicum: "makes file descriptors into capabilities". Capability mode, entered with `cap_enter(2)`, restricts access to global namespaces (file system, PIDs); "Once set, the flag is inherited by future children processes, and may not be cleared." `openat(2)` is constrained to objects under the given directory descriptor; `sysctl` is limited to about 60 of over 15000 parameters; `cap_rights_limit(2)` narrows operations per descriptor. Process descriptors (`pdfork`) replace PIDs. `libcasper` provides services (DNS, opening files) to sandboxed code. https://raw.githubusercontent.com/freebsd/freebsd-src/main/share/man/man4/capsicum.4 and https://raw.githubusercontent.com/freebsd/freebsd-src/main/lib/libsys/cap_enter.2 [read]
- Capsicum is designed for "application and library compartmentalisation" by "appropriately-crafted applications". [read, same pages] [inference] It suits programs written for it, not arbitrary unmodified tool chains that an agent runs (compilers, package managers), which expect global namespaces.
- Jails: hierarchical; `children.max` is zero by default, so a jail cannot create child jails unless allowed; child jails can see and modify only jails they created; a jail's securelevel is never lower than its parent's. https://raw.githubusercontent.com/freebsd/freebsd-src/main/usr.sbin/jail/jail.8 [read]
- Jailed root privilege is an allow list: `prison_priv_check()` ends with "In all remaining cases, deny the privilege request." https://raw.githubusercontent.com/freebsd/freebsd-src/main/sys/kern/kern_jail.c [read]
- [inference] Jails share the host kernel, so the limit is the same as for every process sandbox: a kernel bug reachable from inside is an escape.

### 1.5 Gemini CLI and others

- Gemini CLI offers several back ends chosen by flag or `GEMINI_SANDBOX`: macOS Seatbelt (`sandbox-exec`), Docker/Podman container, Windows native sandbox (uses `icacls` low integrity level, which persists on files afterwards), gVisor via `docker run --runtime=runsc` (described as "Strongest isolation available"), and LXC/LXD (experimental). https://raw.githubusercontent.com/google-gemini/gemini-cli/main/docs/cli/sandbox.md [read]
- Stated limits [read, same file]: the default Seatbelt profile `permissive-open` restricts writes to the project but allows broad reads and network access; `runsc` is not auto-detected.
- Microsoft MXC ("Microsoft eXecution Container"): an SDK for "running untrusted code (model output, plugins, and tools)" with back ends ProcessContainer (Windows default), Windows Sandbox, LXC, bubblewrap (Linux default), Seatbelt (macOS default), MicroVM (Windows x64 only, experimental), Hyperlight, IsolationSession, WSLC. Policy covers filesystem, network, and UI (clipboard, input injection). Its `--audit` mode "turns off all sandbox security". https://raw.githubusercontent.com/microsoft/mxc/main/README.md [read]
- MXC UI policy design principles: default-deny, forward compatible (new fields denied in old configs), flat structure, intent over mechanism, opt-in. https://github.com/microsoft/mxc/blob/df29980a3202f0c4c14cc75c0e188b5965d284fd/docs/backends/process-container/UIPolicy_Schema.md [read]
- Codex uses MXC as its native Windows back end. https://github.com/openai/codex/blob/ed33bb35af89338536c7bbb385da6fdf9eb031c8/codex-rs/mxc-sandbox/README.md [read]
- Linux Landlock (unprivileged, stackable access control): filesystem rules, TCP bind/connect rules, UDP rules in newer ABI versions, scoping of abstract Unix sockets and signals, implicit ptrace restrictions. https://raw.githubusercontent.com/torvalds/linux/master/Documentation/userspace-api/landlock.rst [read, skimmed]
- "Sandlock", a research sandbox built on Landlock and seccomp, about 5 ms start overhead, ASPLOS 2026 workshop. https://arxiv.org/pdf/2605.26298 [excerpt only]

### 1.6 Patterns across this category [inference]

1. Deny-by-default writes and network; reads are often left open (srt, Gemini default) and that is the usual weak point.
2. Network egress goes through a host-side proxy that enforces a domain allow list; the kernel mechanism only guarantees that the proxy is the sole exit.
3. Configuration that later runs outside the sandbox (git hooks, shell rc files, editor task files) is write-protected even inside the writable project.
4. The sandbox must stop the workload from creating new namespaces or sockets that would undo the policy.
5. Sandbox and approval prompt are separate layers; the sandbox exists largely to cut the number of prompts.

---

## 2. Agent isolation with micro-VMs

### 2.1 Firecracker

- Requires KVM: "Firecracker requires read/write access to `/dev/kvm`". "We exclusively use `.metal` instance types, because EC2 only supports KVM on `.metal` instance types." Supports x86_64 and aarch64. https://raw.githubusercontent.com/firecracker-microvm/firecracker/main/docs/getting-started.md [read] (The ".metal only" sentence is out of date relative to the AWS nested virtualization launch in 2.5; the same repository's `comparison-with-kvm.md` says "a `.metal` instance on EC2, or else nested virtualization".)
- Minimal device model (virtio-net, virtio-block, virtio-vsock, balloon, serial, minimal keyboard controller). https://raw.githubusercontent.com/firecracker-microvm/firecracker/main/FAQ.md [read]
- Defense in depth on the host side: seccomp filters by default; production use should start Firecracker through the `jailer` (cgroups, namespaces, privilege drop); guest input is treated as untrusted. https://raw.githubusercontent.com/firecracker-microvm/firecracker/main/docs/design.md [read]
- Host and guest kernels and microcode must be kept patched. https://raw.githubusercontent.com/firecracker-microvm/firecracker/main/docs/prod-host-setup.md [read]
- Development machines: a bare-metal host or "a virtual machine that supports nested virtualization"; Google Compute Engine is the worked example. https://github.com/firecracker-microvm/firecracker/blob/3478dd544fcbbd55a535e573049fbfadb797b04d/docs/dev-machine-setup.md [read]

**New in 2026: Nitro Sandboxes (Firecracker 1.18.0).** A second back end that needs neither KVM nor nested virtualization.

- "Firecracker can launch and manage Nitro Sandboxes as an alternative backend to KVM, from release v1.18", using `/dev/nitro_enclaves` instead of `/dev/kvm`. The sandbox is "isolated from [the parent instance] by the AWS Nitro System". Two modes: confidential (default; parent cannot read guest memory; attestation) and direct. https://github.com/firecracker-microvm/firecracker/blob/3478dd544fcbbd55a535e573049fbfadb797b04d/docs/nitro-sandboxes/README.md [read]
- "Both x86_64 (Intel and AMD) and aarch64 (AWS Graviton) instances are supported. Unlike KVM microVMs, sandboxes do not run on bare-metal instances." The parent kernel needs sandbox support in its `nitro_enclaves` driver; the example uses Amazon Linux 2023 with kernel 6.18. https://github.com/firecracker-microvm/firecracker/blob/3478dd544fcbbd55a535e573049fbfadb797b04d/docs/nitro-sandboxes/getting-started.md [read]
- Limits: no snapshots, no pause/resume, memory donated whole at boot (no overcommit), UEFI boot from an EIF image, PCIe only. https://github.com/firecracker-microvm/firecracker/blob/3478dd544fcbbd55a535e573049fbfadb797b04d/docs/nitro-sandboxes/comparison-with-kvm.md [read]
- Changelog entry: PR 6393 under 1.18.0. https://github.com/firecracker-microvm/firecracker/blob/3478dd544fcbbd55a535e573049fbfadb797b04d/CHANGELOG.md [read]
- [inference] This is the only mechanism found that gives per-agent hardware isolation on arm64 cloud instances without bare metal. It depends on a Linux driver in the parent, so an OpenBSD-derived guest would need its own `nitro_enclaves` driver to use it. Not verified: whether that interface is documented well enough to port.

### 2.2 E2B

- "Firecracker microVMs that resume from a snapshot, run untrusted agent code, and pause when the agent stops." "One Firecracker microVM per sandbox, in its own cgroup and network namespace, with a per-sandbox nftables egress firewall and SNI/Host-inspecting domain allow and deny lists." "The runtime needs Linux with KVM." https://raw.githubusercontent.com/e2b-dev/infra/main/README.md [read]

### 2.3 Docker Sandboxes (`sbx`)

- "Docker Sandboxes run each agent in its own microVM. Five isolation layers protect your host: hypervisor, network, Docker Engine, workspace, and credential proxy." Each sandbox has its own Linux kernel and its own Docker Engine; the agent is a non-root user with sudo, and "The hypervisor boundary is the isolation control, not in-VM privilege separation." https://docs.docker.com/ai/sandboxes/security/isolation/ [read]
- Network: all outbound TCP goes through a host proxy that enforces policy; UDP off by default; ICMP blocked; DNS through an internal resolver that enforces policy. Credentials: the agent sees a sentinel value and the proxy substitutes the real credential after the request leaves the VM. https://docs.docker.com/ai/sandboxes/architecture/ and https://docs.docker.com/ai/sandboxes/security/isolation/ [read]
- Workspace modes: mountless, direct mount ("There is no boundary between the agent's edits and your host filesystem"), and clone mode (host repository read-only, agent works on a private clone). https://docs.docker.com/ai/sandboxes/security/isolation/ [read]
- Stated limits: files the agent edits may execute on the host later (git hooks, CI configuration, IDE task files); local stdio MCP servers run on the host outside the VM; sandbox processes can write to the host clipboard. https://docs.docker.com/ai/sandboxes/security/ and https://docs.docker.com/ai/sandboxes/security/isolation/ [read]
- Requirements: macOS 14+ on Apple silicon; Windows 11 x64 with Windows Hypervisor Platform; Linux (Ubuntu 24.04+) on x86-64 or 64-bit Arm with KVM. "To run local sandboxes inside a virtual machine or virtual desktop infrastructure environment, the environment must support nested virtualization." Cloud sandboxes run on Docker-managed compute "without local virtualization". https://docs.docker.com/ai/sandboxes/install/ and https://docs.docker.com/ai/sandboxes/ [read]

### 2.4 Apple `container` / Containerization, and Kata Containers

- `container` "runs a lightweight VM for each container"; needs Apple silicon and macOS 26. https://raw.githubusercontent.com/apple/container/main/README.md and https://raw.githubusercontent.com/apple/container/main/docs/technical-overview.md [read]
- Containerization uses Virtualization.framework on macOS; the repository also describes a Linux back end, "cloud-hypervisor + KVM", and a test suite that runs "inside an apple/container Linux VM with nested virt enabled (`container run --virtualization`)". https://raw.githubusercontent.com/apple/containerization/main/README.md [read]
- [inference] On a developer's Mac this needs no nested virtualization because the Mac is the bare-metal host. It is not a cloud answer.
- Kata Containers: hypervisors QEMU (x86_64, aarch64, ppc64le, s390x, risc-v), Cloud Hypervisor, Firecracker, Dragonball (x86_64, aarch64). "All supported hypervisors use KVM". https://raw.githubusercontent.com/kata-containers/kata-containers/main/docs/design/virtualization.md [read]
- The per-cloud Kata install guides I looked for (`docs/install/gce-installation-guide.md`, `aws-`, `azure-`) return 404; the directory now holds only `README.md`, `container-manager`, and `minikube-installation-guide.md`. [read: directory listing via GitHub API]
- Anthropic support article (private beta) describes a reference design with one microVM per agent using Kata with Firecracker, needing a Linux host with KVM, and warns that Kata deprecated the runtime Firecracker depends on. https://support.claude.com/en/articles/17316105 [excerpt only]

### 2.5 Which need nested virtualization in the cloud, and who provides it

| System | Needs KVM or equivalent in the host | On a normal cloud VM |
|---|---|---|
| Firecracker (KVM back end), E2B, Kata, Docker Sandboxes on Linux | Yes | Needs nested virtualization or bare metal |
| Firecracker Nitro Sandbox back end | No (`/dev/nitro_enclaves`) | Works on AWS instance types with Nitro Enclaves, x86_64 and Graviton |
| gVisor systrap | No | Works anywhere (Linux only) |
| Apple container | Virtualization.framework | Not applicable (Mac host) |

Sources for the table are the [read] items above.

Cloud support for nested virtualization:

- **AWS**: announced 2026-02-16 for C8i, M8i, R8i virtual instances; KVM and Hyper-V are the supported first-level hypervisors; extended 2026-06-18 to more Intel platforms and GovCloud. "Graviton instances are not currently supported." https://aws.amazon.com/about-aws/whats-new/2026/02/amazon-ec2-nested-virtualization-on-virtual , https://aws.amazon.com/about-aws/whats-new/2026/06/nested-virtualization-intel-us-gov-cloud/ , https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/amazon-ec2-nested-virtualization.html [excerpt only]
- **Google Cloud**: only Linux KVM is supported as the first-level hypervisor; the mechanism is Intel VT-x; an excerpt fragment lists AMD and Arm VMs among those that cannot use it. https://docs.cloud.google.com/compute/docs/instances/nested-virtualization/overview [excerpt only; the unsupported list was truncated in the excerpt]
- **Google Cloud arm64**: C4A metal (bare-metal Axion) is the stated route for workloads that would otherwise need nested virtualization. https://cloud.google.com/blog/products/compute/new-axion-c4a-metal-offers-bare-metal-performance-on-arm [excerpt only]
- **Azure**: Microsoft Q&A answers from 2023 and April 2025 say Arm-based VMs do not support nested virtualization. https://learn.microsoft.com/en-us/answers/questions/2245449/how-to-create-an-arm-vm-with-nested-virtualization [excerpt only; may be stale for current Cobalt sizes]
- **arm64 in general**: Linux KVM has `kvm-arm.mode=nested`: "VHE-based mode with support for nested virtualization. Requires at least ARMv8.4 hardware (with FEAT_NV2)", and it is "experimental and should be used with extreme caution." https://raw.githubusercontent.com/torvalds/linux/master/Documentation/admin-guide/kernel-parameters.txt [read]
- **OpenBSD vmm(4)**: an amd64 man page; "requires at least one CPU with hardware-assisted virtualization capabilities and nested or extended paging capabilities to be present on the host." https://raw.githubusercontent.com/openbsd/src/master/share/man/man4/man4.amd64/vmm.4 (page dated 2026-09-19) [read]
- [inference] As of this survey, no major cloud was confirmed to offer nested virtualization on arm64 virtual instances. On arm64 the choices are bare metal, AWS Nitro Sandboxes, or no hardware isolation. I found no 2025-2026 source on whether OpenBSD vmm runs as a nested guest on these clouds.

---

## 3. Operating-system-level "agentic" designs

### 3.1 Microsoft Windows 11

All of 3.1 is **excerpt only** unless marked; the Microsoft pages were blocked. I tried to read the documentation source repository `MicrosoftDocs/windows-itpro-docs` and it was not accessible (git asked for credentials).

- "Experimental agentic features" setting is off by default and is described as a security feature for agents such as Copilot Actions. https://support.microsoft.com/en-us/windows/ai/ai-features/experimental-agentic-features [excerpt only; article updated 2025-11-17 and 2025-12-05 per excerpt]
- **Agent accounts**: "a separate standard account on your device that agents use when acting on your behalf", provisioned only when the user enables the feature; enables per-agent authorization and access control. Same URL. [excerpt only]
- **Agent workspace**: a contained environment that "runs in a separate Windows session", in parallel with the user's session, with runtime isolation and granular permissions. Same URL. [excerpt only]
- **Scoped folder access**: press coverage says the agent account can request access to six known folders (Documents, Downloads, Desktop, Music, Pictures, Videos). https://www.windowslatest.com/2025/11/18/windows-11-to-add-an-ai-agent-that-runs-in-background-with-access-to-personal-folders/ [excerpt only; secondary source]
- **Stated risk**: agentic AI introduces "novel security risks, such as cross-prompt injection (XPIA), where malicious content embedded in UI elements or documents can override agent instructions". Support URL above. [excerpt only]
- **Principles** (from "Securing AI agents on Windows", blog dated 2025-10-16, and the Windows security book): agents follow least privilege and "cannot hold permissions beyond those of the initiating user, including administrative rights"; users approve queries for their data and actions taken; the workspace is "built on recognized security boundaries that Microsoft defends" under its servicing criteria; agents have distinct identities for auditing. https://blogs.windows.com/windowsexperience/2025/10/16/securing-ai-agents-on-windows/ and https://learn.microsoft.com/en-us/windows/security/book/operating-system-agentic-security [excerpt only]
- I could **not** confirm the exact wording of the published principle list (for example "non-repudiation" or "tamper-evident log"); searches for those phrases returned nothing. [not verified]
- **Agent connectors**: MCP servers registered in an on-device registry, each "contained in a secure environment with their own identity and audit trail"; "Agent ID" distinct from the user ID. https://blogs.windows.com/windowsdeveloper/2025/11/18/ignite-2025-furthering-windows-as-the-premier-platform-for-developers-governed-by-security [excerpt only]
- Windows 365 for Agents (cloud PCs for agents) listed as generally available the week of 2026-06-01. https://learn.microsoft.com/windows-365/agents/whats-new [excerpt only]
- Related primary source that was read: MXC (section 1.5) is Microsoft's open-source containment SDK, and its UI policy document cites an internal Windows "UIContainer" design. [read]

### 3.2 Google Android

All **excerpt only**.

- Google's security post on "Gemini Intelligence" (May 2026): the assistant starts automating a task only when the user asks; visibility through real-time indicators and activity logs in the Privacy Dashboard; open-source components for independent verification; Gemini reaches only apps the user permits; purchases need confirmation; prompt injection from web pages, documents, or third-party app messages is named as the risk. https://blog.google/security/android-gemini-intelligence-security-privacy/
- Android 16 QPR3 added a `computer_control` permission whose dialog says the app can see and interact with other apps' screens in the background. https://9to5google.com/2026/01/15/android-16-qpr3-screen-automation/ [secondary]
- Android 17 QPR2 beta adds an "Agents" entry under Privacy controls. https://androidauthority.com/android-17-qpr2-beta-4-agent-dashboard-3704775 [secondary]
- Google names "consent fatigue" across multi-step tasks as a risk dimension alongside access level, data scope, and action type. https://blog.google/security/android-ai-security-eu-dma/
- ChromeOS: nothing found.

### 3.3 Apple

All **excerpt only**.

- WWDC 2026 session 347 covers security for agentic experiences built on App Intents and Foundation Models; mitigations listed are user confirmation, secure prompt design, and authentication. https://developer.apple.com/videos/play/wwdc2026/347/
- Xcode 27 coding agents reportedly have a filesystem security layer, per-command permissions, plan review, and a separate access model for external agents over MCP. https://ecorpit.com/xcode-27-agent-security/ [secondary, unconfirmed against Apple documentation]
- Developer forum posts ask for a pre-action policy hook, noting that the app sandbox and one-time permission grants do not cover multi-step agent loops. https://developer.apple.com/forums/thread/842359 [requests, not features]
- I found no Apple-published principle list comparable to Microsoft's.

### 3.4 Linux distributions

All **excerpt only**.

- Red Hat blog: a community prototype of an "agentic OS" on fedora-bootc, with the agent as a rootless Podman container managed by Quadlet on a mostly read-only image-based host. A prototype, not a product. https://www.redhat.com/en/blog/building-hardened-image-based-foundation-ai-agents
- openEuler 2026 roadmap mentions an "AgentOS" and a "Conch" sandbox engine with about 100 ms start. https://itsfoss.com/news/openeuler-rebuilding-ai-developer-workflow/ [secondary]
- No Ubuntu, Fedora, or NixOS statement of agent security principles was found.

### 3.5 Common principles across vendors [inference from the excerpts above]

1. The agent gets its own identity (account or ID), distinct from the user, so that access control and audit can tell them apart.
2. The agent never holds more privilege than the initiating user, and usually less.
3. Access to user data is scoped and granted explicitly (known folders, permitted apps).
4. The agent runs in a separate session or container so it works in parallel without owning the user's desktop.
5. Sensitive actions need user confirmation; activity is logged and visible.
6. Prompt injection through content is named as the main unsolved risk; vendors describe supervision and containment, not prevention.
7. Off by default during preview.

---

## 4. Trusted approval path without a graphical secure desktop

### 4.1 Linux Secure Attention Key (SAK)

- Purpose: "protection against trojan password capturing programs. It is an undefeatable way of killing all programs which could be masquerading as login applications." The recommended form is a key sequence bound with `loadkeys`, not Alt-SysRq-k. "Only the superuser may reprogram the SAK key." https://raw.githubusercontent.com/torvalds/linux/master/Documentation/security/sak.rst (document dated 2001-03-18) [read]
- How it resists spoofing: the key is handled in the kernel's keyboard path, and it kills every process that has the console open, so whatever prompt appears next comes from init. [read, same file and sysrq.rst]
- Known weaknesses [read]: "Linux SAK is said to be not a 'true SAK' as is required by systems which implement C2 level security"; it kills unrelated programs that hold `/dev/console` open; "Users need to be taught to enter this key sequence". https://raw.githubusercontent.com/torvalds/linux/master/Documentation/admin-guide/sysrq.rst
- [inference] SAK works only on a physical console keyboard. It has no meaning inside an SSH session, where the server never sees raw key events from trusted hardware. It also establishes a trusted login prompt, not a trusted display of a specific request.

### 4.2 Terminal injection: the main weakness of any same-terminal prompt

- Linux: "Historically the kernel has allowed TIOCSTI, which will push characters into a controlling TTY. This continues to be used as a malicious privilege escalation mechanism". Controlled by `CONFIG_LEGACY_TIOCSTI` and the `dev.tty.legacy_tiocsti` sysctl. https://raw.githubusercontent.com/torvalds/linux/master/drivers/tty/Kconfig [read]
- OpenBSD: `TIOCSTI` does not appear in current `sys/sys/ttycom.h` or `sys/kern/tty.c`. https://raw.githubusercontent.com/openbsd/src/master/sys/sys/ttycom.h and https://raw.githubusercontent.com/openbsd/src/master/sys/kern/tty.c [read: absence confirmed by search of both files] (It was removed in an earlier release; release number not verified here.)
- sudo `use_pty`: "A malicious program run under sudo may be capable of injecting commands into the user's terminal or running a background process that retains access to the user's terminal device even after the main program has finished executing. By running the command in a separate pseudo-terminal, this attack is no longer possible." On by default since sudo 1.9.14. https://raw.githubusercontent.com/sudo-project/sudo/main/docs/sudoers.mdoc.in [read]
- [inference] For a text console or SSH design, software running as the same user can usually open the user's terminal device, write a look-alike prompt, and read what is typed. The prior art says the fix is structural: give the untrusted program a different terminal (new pty) and a different user ID, so it cannot open the terminal that carries approvals.

### 4.3 Windows secure desktop for UAC

- "The consent and credential prompts are displayed on the secure desktop by default. Only Windows processes can access the secure desktop." Policy reference wording: only trusted processes running as SYSTEM run there, and the path from the user desktop must be trusted through the entire chain. https://learn.microsoft.com/windows/security/application-security/application-control/user-account-control/how-it-works [excerpt only]
- Known weakness: Microsoft acknowledges malware can paint an imitation of the secure desktop; the imitation does not gain elevation when the policy is "prompt for consent", but it can capture typed credentials. Same URL. [excerpt only, sentence truncated]
- Ctrl+Alt+Del as the Windows secure attention sequence. [not verified]

### 4.4 Qubes OS dom0 prompts

Read from a clone of QubesOS/qubes-doc at commit a3a30a8e (2026-11-10).

- All inter-VM control traffic passes through dom0, which enforces policy; a policy action of `ask` raises a confirmation dialog in dom0. The source VM's name shown to the service "is provided by dom0, and so is trusted". https://github.com/QubesOS/qubes-doc/blob/a3a30a8e4adf8f6882889be05bc9ae263a287b6a/developer/services/qrexec.rst [read]
- Spoofing resistance: a trusted window manager draws a coloured frame and a `[VM name]` title prefix on every window, so "a rogue AppVM [cannot paint] a window pretending to belong to other AppVM or dom0". https://github.com/QubesOS/qubes-doc/blob/a3a30a8e4adf8f6882889be05bc9ae263a287b6a/developer/system/gui.rst [read]
- A VM may not take the full screen by default, because it could then emulate the whole desktop "and is pretending to be the trusted Window Manager"; the defence is a key combination handled by dom0 that the VM cannot intercept. https://github.com/QubesOS/qubes-doc/blob/a3a30a8e4adf8f6882889be05bc9ae263a287b6a/user/how-to-guides/how-to-enter-fullscreen-mode.rst [read]
- Known weaknesses [read]: Split GPG "doesn't solve the problem of allowing the user to know what is to be signed before the operation gets approved"; approval is cached for a time window (default 5 minutes); preselecting a default target "may decrease security if the user is not careful in reviewing presented prompts". https://github.com/QubesOS/qubes-doc/blob/a3a30a8e4adf8f6882889be05bc9ae263a287b6a/user/security-in-qubes/split-gpg.rst
- A dom0 prompt replacing passwordless root in VMs exists only as a community guide "without any guarantee of safety". https://github.com/QubesOS/qubes-doc/blob/a3a30a8e4adf8f6882889be05bc9ae263a287b6a/user/security-in-qubes/vm-sudo.rst [read]
- [inference] Qubes needs both hardware virtualization and a graphical trusted window manager, so neither premise holds for the planned first release. The transferable ideas are: the approver lives in a domain the requester cannot reach, the requester's identity is stamped by the trusted side, and a reserved key sequence is never forwarded to untrusted code.

### 4.5 SSH agent confirmation and FIDO keys

- `ssh-add -c`: identities are "subject to confirmation before being used for authentication. Confirmation is performed by ssh-askpass(1)"; success is the helper's zero exit status. The helper is chosen through `SSH_ASKPASS` / `SSH_ASKPASS_REQUIRE` and normally opens an X11 window. https://raw.githubusercontent.com/openssh/openssh-portable/master/ssh-add.1 [read]
- [inference] Weaknesses: the helper is an ordinary program running as the same user, located through environment variables, in the same display session; the stock prompt identifies the key, not what is being signed or for which host. On a text-only system there is no standard askpass. (That X11 lets any client send synthetic input is background knowledge. [not verified])
- FIDO keys in OpenSSH: tokens "can be configured to require indication of 'user presence' for each signature operation (typically achieved by requiring the user touch the key)"; the signature includes flags and a counter. "Use of U2F security keys does not automatically imply multi-factor authentication." https://raw.githubusercontent.com/openssh/openssh-portable/master/PROTOCOL.u2f [read]
- `ssh-keygen` options `no-touch-required` and `verify-required` (PIN or biometric) exist. https://raw.githubusercontent.com/openssh/openssh-portable/master/ssh-keygen.1 [read: option names]
- How a touch resists spoofing: the touch sensor is hardware that software on the host cannot actuate. [inference] Weakness: the token shows nothing, so the user cannot tell which request the touch approves; malware can substitute its own request and wait for the user to touch.

### 4.6 Authenticators with displays, and "what you see is what you sign"

- WebAuthn anticipates authenticators "with [their] own display", and where there is none "the client platform needs to display any prompts that would otherwise be shown by the authenticator". The old transaction-text extension (`txAuthSimple`) does not appear anywhere in the current specification source. https://raw.githubusercontent.com/w3c/webauthn/main/index.bs [read: quoted lines; absence confirmed by search]
- W3C Secure Payment Confirmation: the browser itself shows the payee and amount in a dialog and signs them, so the information is presented "in a way that a malicious website (or maliciously introduced JavaScript code on a trusted website) cannot bypass." Adds "browser-bound keys" tied to one device. https://raw.githubusercontent.com/w3c/secure-payment-confirmation/main/spec.bs [read] Latest published draft per search: Candidate Recommendation Draft 2025-12-09, https://www.w3.org/TR/2025/CRD-secure-payment-confirmation-20251209/ [excerpt only]
- [inference] SPC trusts the browser and the operating system; it protects against a malicious web page, not against malware running as the user.
- Hardware wallets: Trezor describes the device screen as "the one display in the signing stack that malware and compromised frontends cannot alter"; "clear signing" has the device decode the transaction itself (ERC-7730); contracts not in the registry "fall back to standard blind signing". https://trezor.io/guides/sending-receiving-staking-funds/interacting-with-smart-contracts/clear-signing-on-trezor [excerpt only] Ledger uses the phrase "What You See Is What You Sign". https://www.ledger.com/academy/security/enable-blind-signing-why-when-and-how-to-stay-safe [excerpt only]
- Banking transaction signing (PSD2 "dynamic linking": the authentication code is bound to amount and payee and shown to the payer on a separate channel). [not verified; the EUR-Lex page was blocked]
- Common weakness of this family [inference, supported by the Trezor excerpt]: the trusted display must be able to render the request in terms a person understands; when it cannot, the design falls back to approving an opaque hash.

### 4.7 Out-of-band phone approval with number matching

- Mechanism: the user must type a number shown on the login screen into the phone app, so "Users cannot approve requests without access to the login screen". https://www.cisa.gov/sites/default/files/publications/fact-sheet-implement-number-matching-in-mfa-applications-508c.pdf (2022) [excerpt only]
- Limits per CISA: push with number matching is "resistant to push bombing, but vulnerable to phishing"; it is an interim measure and weaker than FIDO/WebAuthn. https://cisa.gov/sites/default/files/publications/fact-sheet-implementing-phishing-resistant-mfa-508c.pdf [excerpt only]
- [inference] Against software running as the same user, number matching binds the approval to one specific pending request only if the number and the request description are shown on the phone by a service the local attacker cannot influence. If the number is displayed on the compromised terminal, the attacker can display the number of its own request instead.

### 4.8 Summary for a text-only system [inference]

| Technique | Trusted input | Trusted display of the request | Works over SSH |
|---|---|---|---|
| Linux SAK | yes (kernel keyboard path) | no | no |
| Separate uid + separate pty (sudo `use_pty` idea) | yes, if the agent cannot open the approver's terminal | yes, same condition | yes |
| UAC secure desktop | yes | yes | not applicable |
| Qubes dom0 | yes | partly (identity yes, payload often no) | not applicable |
| `ssh-add -c` | no (same user) | no | needs X11 forwarding |
| FIDO touch | yes (hardware) | no | yes (client-side token) |
| Token or wallet with display | yes | yes, when it can decode the request | yes |
| Phone push with number matching | yes (separate device) | yes, if the phone shows the request | yes |

---

## 5. Hierarchical resource limits that a process can delegate

### 5.1 Linux cgroup v2

Source: https://raw.githubusercontent.com/torvalds/linux/master/Documentation/admin-guide/cgroup-v2.rst [read]

- **Top-down constraint**: "a cgroup can further distribute a resource only if the resource has been distributed to it from the parent." A controller can be enabled in a child only if the parent has it in `cgroup.subtree_control`.
- **No internal process constraint**: "Non-root cgroups can distribute domain resources to their children only when they don't have any processes of their own." Reason given: it "rules out situations where child cgroups compete against internal processes of the parent." The root cgroup is exempt. To subdivide, a cgroup must "create children and transfer all its processes to the children before enabling controllers".
- **Delegation model**: two ways. To a less privileged user, by granting write access to the directory and its `cgroup.procs`, `cgroup.threads`, `cgroup.subtree_control`; or to a cgroup namespace with the `nsdelegate` mount option. The delegatee must **not** be able to write the resource control files of the delegated directory itself, because those "control the distribution of the parent's resources".
- **Hierarchical enforcement**: "regardless of what happens in the delegated sub-hierarchy, nothing can escape the resource restrictions imposed by the parent."
- **Delegation containment**: "processes can't be moved into or out of the sub-hierarchy by the delegatee." A non-root writer needs write access to `cgroup.procs` of the destination and of the **common ancestor** of source and destination. With namespaces, both cgroups must be reachable from the namespace.
- Limits "can be over-committed - the sum of the limits of children can exceed the amount of resource available to the parent"; the same file distinguishes four distribution models: weights, limits, protections, allocations.
- Depth and count of delegated sub-hierarchies are bounded with `cgroup.max.descendants` and `cgroup.max.depth`; `cgroup.kill` and `cgroup.freeze` act on a whole subtree; `pids.max` limits process count.
- systemd's delegation guide restates two rules: "no-processes-in-inner-nodes" (kernel-enforced on v2) and "single-writer" (each cgroup has one manager; not kernel-enforced), and describes `Delegate=`. https://raw.githubusercontent.com/systemd/systemd/main/docs/CGROUP_DELEGATION.md [read]

### 5.2 FreeBSD RACCT / rctl

- Subjects: `process`, `user`, `loginclass`, `jail`. Rule syntax `subject:subject-id:resource:action=amount/per`, where `per` selects the entity the amount is accounted against (for example `loginclass:users:vmemoryuse:deny=100M/process`). https://raw.githubusercontent.com/freebsd/freebsd-src/main/usr.bin/rctl/rctl.8 [read] (The path `bin/rctl/rctl.8` returns 404.)
- Resources [read, same page]: cputime, datasize, stacksize, coredumpsize, memoryuse, memorylocked, maxproc, openfiles, vmemoryuse, pseudoterminals, swapuse, nthr, msgqqueued, msgqsize, nmsgq, nsem, nsemop, nshm, shmsize, wallclock, pcpu, readbps, writebps, readiops, writeiops.
- Actions [read]: `deny` (not for cputime, wallclock, or the four I/O rate resources), `log`, `devctl`, `sig*`, `throttle` (I/O rate resources only).
- Documented bugs [read]: "Limiting memoryuse may kill the machine due to thrashing"; I/O counters are approximations taken in the filesystem layer; write counters reflect writes to cache, not devices.
- Kernel options `RACCT` and `RCTL`; tunable `kern.racct.enable`. https://raw.githubusercontent.com/freebsd/freebsd-src/main/share/man/man4/rctl.4 [read]
- **Do limits nest?** Only along the jail hierarchy. Each charge is added to the process, its real user, its login class, and its jail **and every ancestor jail** (`for (pr = cred->cr_prison; pr != NULL; pr = pr->pr_parent)` in `racct_add_cred_locked`). There is no general tree of resource groups. https://raw.githubusercontent.com/freebsd/freebsd-src/main/sys/kern/kern_racct.c [read]
- **Process rules and children**: at fork, rules whose subject is the parent process are **duplicated** with the child as subject (`rctl_proc_fork`). So a per-process rule gives each descendant its own copy of the limit; it does not cap the subtree's total. https://raw.githubusercontent.com/freebsd/freebsd-src/main/sys/kern/kern_rctl.c [read] [inference for the second sentence]
- Some resources are marked inheritable: the child starts with the parent's usage (`RACCT_INHERITABLE`). https://raw.githubusercontent.com/freebsd/freebsd-src/main/sys/sys/racct.h and kern_racct.c [read]
- **Delegation: none.** Adding a rule requires `PRIV_RCTL_ADD_RULE`; removing requires `PRIV_RCTL_REMOVE_RULE`; reading usage, rules, and limits each require a privilege too. [read, kern_rctl.c] No `PRIV_RCTL_*` privilege appears in the jail allow list in `kern_jail.c`, whose default is to deny. [read: absence confirmed by search] [inference] Therefore neither an unprivileged process nor root inside a jail can set limits for its children; only host root can.

### 5.3 Solaris / illumos resource controls

- Containment levels: process, task, project, zone. Controls are named by level (`process.max-*`, `task.max-lwps`, `task.max-processes`, `task.max-cpu-time`, `project.cpu-shares`, `project.cpu-cap`, `project.max-lwps`, `zone.cpu-shares`, `zone.cpu-cap`, `zone.max-lwps`, `zone.max-swap`, and others). https://raw.githubusercontent.com/illumos/illumos-gate/master/usr/src/man/man7/resource_controls.7 (page dated 2021-01-23) [read] (The path `resource-controls.7` with a hyphen returns 404.)
- Three privilege levels per threshold value: **basic** ("Can be modified by the owner of the calling process"), **privileged** (needs `sys_resource`, or `proc_owner` through `prctl`), **system** (fixed for the life of the OS instance). "Any number of privileged values can be defined, and only one basic value is allowed." A `lowerable` flag means "Superuser privileges are not required to lower the privileged values for this control." [read, same page]
- Nesting rule: "A resource control can exist at each containment level in the process model. If resource controls are active on the same resource at different container levels, the smallest container's control is enforced first." [read]
- Two-level share distribution: "CPU shares are first allocated to the zone, and then further subdivided among projects within the zone". When zone and project CPU caps both apply, "the minimum value takes precedence". [read]
- "Resource controls are inherited from the predecessor process or task." Programmatic interface `setrctl(2)`. https://raw.githubusercontent.com/illumos/illumos-gate/master/usr/src/man/man2/setrctl.2 [read]
- An unprivileged user can start a new task with `newtask` (and move a running process into one); a task can be finalized so that no further task changes happen inside it. https://raw.githubusercontent.com/illumos/illumos-gate/master/usr/src/man/man1/newtask.1 [read, skimmed]
- [inference] illumos has a fixed-depth hierarchy (zone, project, task, process), not an arbitrary tree. Its delegation idea is the basic level: an owner may tighten its own limits without privilege, never loosen beyond the privileged value.

### 5.4 Design rules worth carrying over [inference]

1. A child can only subdivide what it was given; enforcement is hierarchical so nothing below can exceed an ancestor's limit (cgroup v2, illumos, FreeBSD jails).
2. The delegatee controls the layout below its node but cannot write the knobs on its own node, since those belong to the parent (cgroup v2).
3. Processes sit only at leaves when resources are being divided (cgroup v2 "no internal processes").
4. A delegatee cannot move processes across the delegation boundary; the check is on the common ancestor (cgroup v2).
5. Lowering your own limit needs no privilege; raising it does (illumos basic and lowerable).
6. Bound the delegated tree's depth and size (cgroup v2 `max.depth`, `max.descendants`; FreeBSD `children.max`).
7. A limit copied to each child at fork is not a subtree budget (FreeBSD process rules, classic rlimits).

---

## What could not be verified

- Exact text of Microsoft's agentic security principles and the consent flow; all Microsoft pages were blocked and the documentation repository was inaccessible.
- Claude Code product documentation and both Anthropic engineering posts (excerpts only).
- AWS, Google Cloud, and Azure nested virtualization pages (excerpts only); in particular the complete Google list of unsupported machine types, and whether current Azure Arm sizes still lack nested virtualization.
- Whether OpenBSD vmm works as a nested guest on any cloud in 2025-2026: no source found.
- Apple's own documentation of Xcode 27 agent controls; ChromeOS; any Linux distribution's published principles.
- PSD2 dynamic linking text; Windows secure attention sequence; the OpenBSD release that removed TIOCSTI.
- Contents of the Codex Seatbelt profiles and the Codex auto-review page were not read.
- Kata's per-cloud installation guides no longer exist at the paths I tried.
