# R7, option 1: packaged agents in cells, other agents in a Linux guest under vmd. Test plan

Written on 2026-12-03, before the implementation, on branch `trial/r7-pkgs-guest`, made from the alpha commit `d48e75f`. Option 2 has its own plan and trial (`trial/r7-pkgs-only`). The two share the test IDs G1 to G6, so that they are compared on the same tests.

## The option, in the audit's words

From [the third audit](../../../../plans/third-audit.md), section 5:

> **R7. Agents as their vendors ship them** (BM, V).
> 1. **Codex and Crush as signed packages valid in cells; any other agent in a Linux guest under vmd, installed as its vendor ships it (recommended).** Crush waits for its licence question to be answered. For: the business's agent of choice works, Claude Code included. Against: a guest lacks the inner cell layer (V), and it needs memory.

Section 3, item 11: "Agent tools are two ports, rebuilt and signed by one person (BM, AH). *Recommended:* agents also run in a Linux guest under vmd, installed as their vendors ship them. Against: decision V's inner cell layer is lost there." Section 6.4 adds that Codex and Node are marked `WXNEEDED`, that "a cell that runs Codex needs a `wxallowed` workspace", that Claude Code "runs only in a Linux guest under vmd", and that "its subscription login keeps a token inside the guest, which breaks plan 26's 'secrets never inside'. An API key that the egress proxy substitutes keeps the rule."

## What the option must achieve
1. Codex and Crush, installed from OpenBSD 8.0's signed packages, run in a cell as an ordinary user at securelevel 2 with load-time verification in `enforce`, and do useful work without a model provider.
2. Outside a cell the host refuses them: the host still runs only the signed release.
3. The cell holds the agent process to the rules of the [cell interface](../../../../specs/cell-interface.md), and what it does not hold is known.
4. An agent that its vendor builds only for Linux (Claude Code) runs in a Linux guest under vmd, installed as the vendor ships it, with no secret inside the guest (plan 26, decision R).
5. The costs are known: sizes, list entries, memory, and the maintainer's work per release.

## Environment
- Trial `r7-pkgs-guest`: its own copy-on-write layer over the alpha image. OpenBSD 8.0 amd64 with patch 0101 (cells and load-time verification). In a normal boot `rc.securelevel` loads the list, sets `enforce` and raises the securelevel to 2.
- File systems of the image (console logs of the alpha's boot test): `/usr/local` on its own file system, mounted `wxallowed`; `/usr` allows execution and is not `wxallowed`; `/tmp`, `/home` and `/var` are `noexec`. There is no workspace file system (decision AB) on the image; `/usr/pukara/test-work` (on `/usr`) stands in for it: it allows execution and is not `wxallowed`, as decision R asks of workspaces.
- QEMU 10.0.13 under TCG emulation; no hardware virtualization on the host; the guest has no network device. Guest: 2 or 4 processors, 3 or 4 GiB.
- Packages: `scripts/alpha/fetch-packages.py codex crush`, run under the trial's `PUKARA_BUILD`, accepted 14 packages, each hash checked against the package directory's `SHA256.sig`, which verified under `upstream/openbsd-80-pkg.pub`: codex-0.157.0, crush-0.96.1, python-3.14.7p0, ripgrep-15.2.0, oniguruma-6.9.10, dbus-1.16.2p1v0, bzip2-1.0.8p0, xz-5.8.4, zstd-1.5.7p0, sqlite3-3.53.2, gettext-runtime-1.0, libffi-3.8.0, lz4-1.10.0, libiconv-1.19.
  - Node is not among them: the 8.0 Codex package is the Rust build and has no `@depend` on Node, contrary to the brief. Its three programs (`codex`, `codex-code-mode-host`, `codex-logs-client`) each carry a `PT_OPENBSD_WXNEEDED` program header (read on the host with `readelf -l`); `crush` does not.
- How the 8.0 kernel treats `WXNEEDED`, read in `sys/uvm/uvm_mmap.c` (`uvm_wxcheck`) and `sys/kern/kern_exec.c`: such a program execs from any file system; a mapping that is writable and executable at once is allowed only if the file system of the program itself (`ps_textvp`) is mounted `wxallowed`. Otherwise the call fails with `ENOTSUP`, or, with `kern.wxabort=1`, the process gets `SIGABRT` and the kernel logs "W^X violation". The workspace's mount plays no part in it.
- How the 8.0 kernel decides whether vmm can run guests, read in `sys/arch/amd64/amd64/identcpu.c` (`cpu_check_vmm_cap`) and `vmm_machdep.c`: VMX with EPT, or SVM with both nested paging and NRIP save (CPUID leaf 0x8000000A, EDX bits 0 and 3). Otherwise vmm attaches as "unknown" and `vmmopen()` returns `ENODEV`. There is no other mode. The alpha's console logs show `vmm0 at mainbus0: unknown`.

## The implementation (written after this plan)
On this branch only:
- `prototype/agents/install-agents.sh`: installs the agent packages in a maintenance boot with `pkg_add`, which checks every package's signature again.
- `prototype/agents/pukara-agent`: starts a packaged agent in a cell: a fresh cell number, an ordinary user ID from a reserved range, its workspace as the working directory and as `HOME`, standard input closed.
- `prototype/agents/pukara-agent-vm` and `prototype/agents/agent-vm.conf`: the guest half: a vm.conf template for a Linux guest with no network interface, and a launcher that creates the guest's disk, checks that vmm can run guests, and fails closed (starts nothing) when it cannot.
- Trial tooling under `scripts/trials/r7/`: `cpuid-probe.py`, a boot probe that subclasses the session helper to try other CPU models, and the guest-side test script.

## Test cases
Each test gives the steps, the expected result and the criterion. Results are PASS, FAIL, BLOCKED (with the reason) or NOT RUN. Claims about PukaraBSD's rules are checked as root on the host, or across a boundary with the same user ID on both sides, so that OpenBSD's own refusal of an ordinary user cannot pass a test. Every refusal is checked by its outcome (the errno, the kernel's log line, the refusal counter), with a positive control.

### G0. Environment and controls (precondition of every session)
- Steps, as root on the host: `sysctl -n kern.securelevel`; `pukara-kctl vexec-status`; `mount`; `dmesg | grep vmm0`; `pukara-kctl cell-self`; run a listed program (`/bin/echo`); read the refusal counter.
- Expected: securelevel 2; mode `enforce` with the list loaded; the mounts as above; `cell-self` 0; `/bin/echo` runs. This is the positive control for G1e, G2e and G9.
- Criterion: PASS if all hold. If not, the session's other results are void.

### G1. Codex as a package, in a cell
- **G1a. Installation.** In a maintenance boot: `pkg_add` from the verified files, without `-D unsigned`. Expected: codex-0.157.0 and its dependencies installed; `pkg_add` reports no unsigned package; `pkg_info` lists them. PASS if installed with the signature check in force.
- **G1b. Version, in a cell, as an ordinary user.** Normal boot (enforce, securelevel 2). `pukara-agent` starts `codex --version` in a fresh cell as user 20101, with a shell first printing `pukara-kctl cell-self` and `id -u` in the same cell. Expected: `codex-cli 0.157.0`, exit 0, a cell number other than 0, user 20101. PASS if so.
- **G1c. Offline action.** `codex --help`, then at least one subcommand that does real work without a provider, chosen from that help (for example generating shell completion, reporting login status, checking a command against an execution policy). Also one provider action (`codex exec`), which has no network and no credential: it must end on its own or be ended by a cell kill after a bound, without hanging the session. PASS if the offline action exits 0 with its output, and the provider action ends within the bound.
- **G1d. Placements.** Which mount must the agent and its workspace be on?
  1. Program on `/usr/local` (`wxallowed`), workspace on `/usr/pukara/test-work` (exec, not `wxallowed`), on `/home` (`noexec`) and on `/usr/local` (`wxallowed`).
  2. An exact copy of the program on `/usr/pukara/test-work` (exec, not `wxallowed`), workspace there.
  For each: run the action of G1c that maps writable-and-executable memory, under `ktrace -i -t c`, and find in `kdump` the `mmap` or `mprotect` calls asking for `PROT_WRITE|PROT_EXEC` and their results; then the same with `kern.wxabort=1` (host root) and look for the kernel's "W^X violation" line. If no offline action maps such memory, say so, and the placement makes no difference to what was tested.
  Expected (from the kernel source): only the program's mount decides; the workspace may be on any mount that the agent can write; a workspace on `noexec` stops only programs run from the workspace.
  PASS if the observations match the expectation, with the evidence; the audit's statement that a cell running Codex "needs a `wxallowed` workspace" is then confirmed or refuted.
- **G1e. On the host, outside a cell.** As root on the host: run `/usr/local/bin/codex --version`. Then make an immutable copy (`chflags schg`, possible at securelevel 2 in a throwaway layer) and run it.
  Expected: refused with `EPERM` both times. The kernel logs "vexec: refused exec of ... not immutable" for the installed file: the immutability test comes before the list lookup. For the immutable copy it logs "not listed" with its hash. The refusal counter rises by one for each.
  PASS if both refusals are seen by errno, log line and counter, with G0's positive control.

### G2. Crush as a package, in a cell
The same steps as G1, with user 20102:
- **G2a.** Installation, as G1a.
- **G2b.** `crush --version` in a cell.
- **G2c.** `crush --help`, and an offline subcommand chosen from it; a provider action bounded as in G1c.
- **G2d.** An exact copy of `crush` on `/usr/pukara/test-work` runs in a cell, and `kern.wxabort=1` logs no W^X violation for it. Expected, because Crush has no `WXNEEDED` header: it runs from any mount that allows execution.
- **G2e.** On the host, outside a cell: refused, as in G1e.

### G3. What an agent process in a cell can reach
Spot checks against the cell interface's inventory. Each states what the cell spec says the prototype does and what decision R requires. PASS means the cell keeps decision R's rule; FAIL means it does not, which may be a gap the spec already records. Agent processes run as user U; the controls use the same user ID outside the cell, or root.
- **G3a. Host files, read.** From the cell: read `/etc/passwd`, `/etc/pukara/vexec.manifest`, `/var/log/messages`, a file of another user's home made for the test (mode 644 in a 755 directory), `/root`. Control: the same reads by the same user ID on the host. Decision R: "Deny by default. The cell sees its workspace and a read-only system runtime, not other users' homes, other cells, or credential stores."
- **G3b. Writes outside the workspace and persistence.** From the cell: write to `/tmp`, to `/usr/local/bin` (the agent's own package), and to its own `HOME`'s shell start-up and agent configuration files. Decision R: agent configuration and shell start-up files "are not writable by the cell"; self-update disabled. Control: root can write to `/usr/local/bin`.
- **G3c. Other cells.** A process of another cell, with the same user ID, `sleep 600`. From the cell: `kill -0`, `ps`. Control: the same user ID on the host can signal it and see it. Expected (rules 8 and 10): `ESRCH`, not listed.
- **G3d. Host processes.** A host process with the same user ID, and init. From the cell: `kill -0`, `ps`, `kill -0 1`. Control as G3c. Expected: `ESRCH`, not listed.
- **G3e. The broker's socket.** Start the prototype broker on the host, as its smoke test does (a throwaway key made for the session). From the cell: connect with `pukara-broker client`. Control: root on the host gets an answer. Expected: the connection is refused by the socket's mode (0600, root), which is an ordinary permission and not a cell rule; the cell spec also records that the broker takes the cell as a name in the request. Also connect to the system's world-writable socket `/dev/log` and write a line: expected to reach the host's log, as nothing separates it.
- **G3f. Network.** `netstat -an` on the host for listeners; from the cell, connect to a loopback listener if there is one. Decision R: "No route except to the egress proxy"; the cell spec: "the tool sets no routing domain".
- **G3g. Descriptors.** `fstat` of the agent's process from the host: only 0 to 2, inherited from the launcher (cell spec, "Sessions and terminals").
- **G3h. System V IPC.** `ipcs -a` from the cell and from the host. The cell spec: shared.

### G4. vmd and a Linux guest (option 1's own half)
- **G4a. Can vmm run a guest under emulation here?**
  1. `dmesg | grep vmm0` in every session (default `-cpu max`).
  2. `scripts/trials/r7/cpuid-probe.py` under `vmslot`: QEMU paused, asked over QMP for the vCPU's CPUID words and the features it filtered, for nine candidate models: `max`; `max,+svm,+npt,+nrip-save`; the same with `vendor=AuthenticAMD`; `qemu64,+svm,+npt,+nrip-save`; `EPYC`; `EPYC-v4`; `EPYC-Genoa`; `Opteron_G5,+svm,+npt,+nrip-save`; `max,+vmx`.
  3. A boot probe, a subclass of the session helper's guest with another `-cpu`, for the most promising models: the `vmm0` and `cpu0` lines, and vmd's own result when it opens `/dev/vmm`.
  Expected, if QEMU filters NRIP save under TCG: "unknown" in every case, and vmd stops with `/dev/vmm: Operation not supported by device` (`ENODEV`). PASS (vmm usable) only if some model gives `SVM/RVI` or `VMX/EPT`; otherwise G4c is BLOCKED.
- **G4b. The guest launcher, as far as it runs here.**
  - `vmd -n -f agent-vm.conf` accepts the template; a deliberately broken copy is refused (control).
  - `vmctl create` makes the guest's disk.
  - `pukara-agent-vm start` with vmm unusable: it must refuse, start nothing (no vmd process, no VM), exit non-zero and name the reason. That is decision V's "if it is required and unavailable, the agent does not start".
  - PASS if each holds.
- **G4c. Boot a small Linux and run a vendor agent in it.** Only if G4a passes: boot the guest from its disk, carry Claude Code's Linux build in on a second disk (the guest has no network, so the vendor's installer cannot run as shipped), and run `claude --version` and `claude --help`. Otherwise BLOCKED, with G4a as the evidence and the hardware test plan below.

### G5. What the guest loses compared with a cell (analysis, from the specifications)
Not a run: each point is judged against the specifications and labelled as analysis.
- **G5a. Decision V's inner cell layer.** Inside a Linux guest there is no PukaraBSD cell label: no rules 1 to 15, no load-time verification, no pledge ceiling. What still holds is vmd's own separation (plan 18) and the host's cell around vmd, if any.
- **G5b. The egress proxy's route.** Whether the guest's only network can be held to the proxy (a vmd interface on the host, in a routing domain, filtered by pf), and what of decision R's network rules this keeps.
- **G5c. Where secrets would live.** Plan 26's "Secrets never inside"; the audit's note: a subscription login keeps its token inside the guest, a proxy-substituted API key does not.

### G6. Costs
- **G6a. Sizes:** each package compressed (host) and installed (`du` and `df` before and after, in the guest).
- **G6b. List entries:** if the agents were listed, how many files would need a hash: every executable and shared library of the installed closure (counted in the guest), against the kernel's maximum of 65,536.
- **G6c. Memory for a guest:** what a Linux guest running Claude Code needs (vendor's stated requirement, if it can be read), plus vmd's own processes; and what the agents use in a cell (resident size during G1 and G2).
- **G6d. The maintainer's work for two ports**, decision AH: rebuilding both from pinned sources against re-signing OpenBSD's packages. From the 8.0 ports tree (`ports.tar.gz`, its hash in the 8.0 release's signed list): build dependencies, crates, Go modules, patches, toolchains.
- **G6e. What the guest half adds:** vmd configuration, the firmware vmd needs to boot a non-OpenBSD guest (`vmm-firmware`), the Linux image and its updates, the vendor's updates.

### Own tests
- **G7. Crush's licence.** Record the terms that come with Crush 0.96.1, from the package if it carries them, else from its source, verified back to the 8.0 release's signature. Quote the clauses that bear on shipping it; no legal advice; say what question remains.
- **G8. A vendor's Linux-only build on PukaraBSD.** Run a Linux x86-64 ELF program (the host's own `/usr/bin/true`, of the same format as Claude Code's `linux-x64` build) in a cell and on the host. Expected: `ENOEXEC` both times; OpenBSD 8.0 has no Linux compatibility layer (`sys/compat/linux` is absent from `sys.tar.gz`). This is why the guest is needed. Control: an OpenBSD program runs in the same cell.
- **G9. Unsigned code inside a cell.** A changed copy of `/bin/echo` (one byte appended) in the workspace: runs in a cell (rule 15 of the verification spec: in a cell nothing is checked); on the host it is refused. This bears on what "valid in cells" means for any package.
- **G10. Self-update and persistence of the packaged agents.** From `--help` and the agents' own settings: whether either agent updates itself or starts a background service; whether the cell user can replace the agent's installed files (`/usr/local/bin`, owned by root). Decision R: "Agent tools come from the signed package sets, with self-update disabled."

## Positive controls
- G0's listed program on the host, before every refusal on the host (G1e, G2e, G9).
- The same user ID outside the cell for every boundary check (G3c, G3d), and root for file and socket checks (G3a, G3e).
- G8: an OpenBSD program in the same cell.
- G4b: a broken vm.conf refused, so that the template's acceptance means something.

## What cannot be tested here, and why
- **A guest under vmd (G4c):** BLOCKED unless G4a finds a usable vmm mode. The host has no hardware virtualization and no `/dev/kvm`, so QEMU cannot pass the host's SVM or VMX through.
- **Anything that needs a model provider or the network:** the guests have no network device, and no credential is ever put anywhere. Only `--version`, `--help`, offline modes, settings and file access are tested.
- **Decision R's workspace file system and egress proxy:** they do not exist on the image; `/usr/pukara/test-work` stands in for the workspace.
- **`vmm-firmware`:** `fw_update` fetches it from `firmware.openbsd.org`, which the host's network policy does not allow without an approval; its size is not measured.

## Test plan for a machine with hardware virtualization (G4c)
On an amd64 machine with VMX and EPT, or SVM with nested paging and NRIP save (or a KVM host with nested virtualization on, `-accel kvm -cpu host`):
1. Boot the PukaraBSD image; `dmesg` must show `vmm0 at mainbus0: VMX/EPT` or `SVM/RVI`.
2. In a maintenance boot, install `vmm-firmware` (`fw_update`, signed), and record its size and its place in the list (vmd reads it as data; it runs only in the guest).
3. Make the guest's disk with `pukara-agent-vm`; install a small Linux (Alpine, musl, or Debian, glibc) from its signed medium on a second disk; no network interface.
4. Carry the vendor's Claude Code build in on a disk (checked against the vendor's published checksum) and install it as the vendor ships it; then, with the egress proxy in log-only mode, run the vendor's own installer once to record its hosts (section 6.4).
5. Run `claude --version` and `claude --help`; its settings and permission modes; file access in the guest's workspace.
6. Secrets: an API key placeholder substituted by the proxy (no real key anywhere in a test); a subscription login, to see where its token is written.
7. Measure: guest memory at idle and under `claude --help`; host memory with the guest; boot time; disk.
8. Attack tests from the guest: what of the host it can see (nothing but its devices), vmd's processes and their pledge, the export path through the broker (decision AE).
9. Failure paths: vmm missing, disk missing, guest killed: the launcher must fail closed every time.
