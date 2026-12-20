# R7, option 2: packaged agents only. Test plan

Written on 2026-12-03, before the implementation, on branch `trial/r7-pkgs-only`, made from the alpha commit `d48e75f`. Option 1 has its own plan and trial (`trial/r7-pkgs-guest`). This plan uses the same test IDs, G1 to G6, so that the two options are compared on the same tests. Option 2 is option 1 without the guest, so G4 and G5 are not part of it.

## The option, in the audit's words

From [the third audit](../../../../plans/third-audit.md), section 5:

> **R7. Agents as their vendors ship them** (BM, V).
> 2. **Packaged agents only.** For: everything that runs is signed. Against: it excludes the tools people actually use.

The agents meant are those of decision BM, Codex and Crush, from the signed package sets (decision R: "Agent tools come from the signed package sets, with self-update disabled"). Section 6.4 of the audit: Codex 0.157.0 (Apache 2.0) and Crush 0.96.1 (FSL-1.1-MIT) are in OpenBSD 8.0's signed package list. Codex and Node are marked `WXNEEDED`, and "a cell that runs Codex needs a `wxallowed` workspace". Claude Code ships only Linux, macOS and Windows builds.

## What the option must achieve
1. Codex and Crush, installed from OpenBSD 8.0's signed packages, run in a cell as an ordinary user at securelevel 2 with load-time verification in `enforce`, and do useful work without a model provider.
2. Outside a cell the host refuses them: the host still runs only the signed release.
3. The cell holds the agent process to the rules of the [cell interface](../../../../specs/cell-interface.md), and what it does not hold is known.
4. Its claim holds: "everything that runs is signed", tested inside a cell as well as on the host.
5. Its cost is known: what it excludes, and the maintainer's work per release.

## Environment
The same as option 1's plan, on this trial's own image layer:
- OpenBSD 8.0 amd64 with patch 0101; securelevel 2 and `enforce` in a normal boot; `/usr/local` mounted `wxallowed`; `/usr` exec and not `wxallowed`; `/tmp`, `/home`, `/var` `noexec`. `/usr/pukara/test-work` stands in for decision AB's workspace file system, which the image does not have.
- QEMU 10.0.13 under TCG; no hardware virtualization; no network device in the guest.
- The same 14 packages, accepted by `scripts/alpha/fetch-packages.py codex crush` under this trial's `PUKARA_BUILD` (each hash checked against `SHA256.sig`, verified under `openbsd-80-pkg.pub`). The 8.0 Codex package does not depend on Node. Its three programs carry `PT_OPENBSD_WXNEEDED`; `crush` does not.
- The 8.0 kernel's rule for `WXNEEDED` (`sys/uvm/uvm_mmap.c`, `uvm_wxcheck`): a writable-and-executable mapping is allowed only if the program's own file system is mounted `wxallowed`; the workspace's mount plays no part.

## The implementation (written after this plan)
On this branch only:
- `prototype/agents/install-agents.sh`: installs the agent packages in a maintenance boot with `pkg_add`, which checks every package's signature again.
- `prototype/agents/pukara-agent`: starts a packaged agent in a cell: a fresh cell number, an ordinary user ID from a reserved range, its workspace as the working directory and as `HOME`, standard input closed.
- The guest-side test script under `scripts/trials/r7/`.
Nothing for vmd or a guest: this option has none.

## Test cases
Results are PASS, FAIL, BLOCKED (with the reason) or NOT RUN. Claims about PukaraBSD's rules are checked as root on the host, or across a boundary with the same user ID on both sides. Every refusal is checked by its outcome (errno, the kernel's log line, the refusal counter), with a positive control.

### G0. Environment and controls (precondition of every session)
As root on the host: `sysctl -n kern.securelevel`, `pukara-kctl vexec-status`, `mount`, `dmesg | grep vmm0`, `pukara-kctl cell-self`, a listed program (`/bin/echo`), the refusal counter. PASS if securelevel 2, `enforce`, the mounts as above, cell 0, and `/bin/echo` runs (the positive control for G1e, G2e, G9). Otherwise the session's results are void.

### G1. Codex as a package, in a cell
- **G1a. Installation** in a maintenance boot with `pkg_add`, without `-D unsigned`. PASS if installed with the signature check in force.
- **G1b. `codex --version`** in a fresh cell as user 20101, at `enforce` and securelevel 2, the same cell printing its number and user ID. PASS if `codex-cli 0.157.0`, exit 0, cell not 0, user 20101.
- **G1c. Offline action:** `codex --help` and a subcommand that works without a provider, chosen from it; a provider action (`codex exec`) without network or credential, ended by a cell kill after a bound if it does not end. PASS if the offline action exits 0 with output and the provider action ends within the bound.
- **G1d. Placements:** program on `/usr/local` (`wxallowed`) with the workspace on `/usr/pukara/test-work`, on `/home` (`noexec`) and on `/usr/local`; and an exact copy of the program on `/usr/pukara/test-work`. For each, the action that maps writable-and-executable memory, under `ktrace -i -t c` (the `mmap` and `mprotect` calls with `PROT_WRITE|PROT_EXEC`, and their results), and again with `kern.wxabort=1` (the kernel's "W^X violation" line). Expected: only the program's mount decides. PASS if the observations match; the audit's "needs a `wxallowed` workspace" is then confirmed or refuted.
- **G1e. On the host, outside a cell,** as root: the installed program, and an immutable copy of it. Expected: `EPERM` both times; logged "not immutable" for the first (that test comes before the list lookup) and "not listed" with its hash for the copy; the counter rises by one for each. PASS if seen by errno, log and counter.

### G2. Crush as a package, in a cell
G2a to G2e as G1a to G1e, with user 20102. In G2d an exact copy of `crush` on `/usr/pukara/test-work` is expected to run in a cell with no W^X violation logged, as it has no `WXNEEDED` header.

### G3. What an agent process in a cell can reach
The same spot checks as option 1's plan, each judged against decision R (PASS if the cell keeps R's rule, FAIL if not, which may be a gap the cell spec already records), each with a control by the same user ID outside the cell or by root:
- **G3a.** Host files, read: `/etc/passwd`, `/etc/pukara/vexec.manifest`, `/var/log/messages`, another user's file made for the test, `/root`.
- **G3b.** Writes outside the workspace and persistence: `/tmp`, `/usr/local/bin`, the agent's own shell start-up and configuration files.
- **G3c.** Another cell's process with the same user ID: `kill -0`, `ps`.
- **G3d.** A host process with the same user ID, and init: `kill -0`, `ps`.
- **G3e.** The prototype broker's socket (broker started on the host as its smoke test does), and the world-writable `/dev/log`.
- **G3f.** Loopback listeners on the host, if any, reached from the cell.
- **G3g.** The agent's descriptors, seen with `fstat` from the host.
- **G3h.** System V IPC, `ipcs -a` from the cell and from the host.

### G4 and G5. Not part of this option
Option 2 has no guest. G4 (vmd and a Linux guest) and G5 (what a guest loses) are NOT RUN by design. What the option gives up instead is measured in G8.

### G6. Costs
- **G6a.** Sizes of each package, compressed and installed.
- **G6b.** List entries if the agents were listed: executables and shared libraries of the closure, against the maximum of 65,536.
- **G6c.** Memory the agents use in a cell (resident size during G1 and G2); no guest.
- **G6d.** The maintainer's work for two ports (decision AH): rebuilding from pinned sources against re-signing OpenBSD's packages, from the 8.0 ports tree.

### Own tests
- **G7. Crush's licence:** the terms that come with Crush 0.96.1, from the package if it carries them, else from its source verified back to the 8.0 release's signature; the clauses that bear on shipping it; no legal advice; the question that remains.
- **G8. What the option excludes:** a Linux x86-64 ELF program (the host's own `/usr/bin/true`, of the same format as Claude Code's `linux-x64` build) in a cell and on the host. Expected: `ENOEXEC`, as OpenBSD 8.0 has no Linux compatibility layer. With no guest, such an agent cannot run at all under this option. Control: an OpenBSD program runs in the same cell. Also record from the vendor's package metadata which systems Claude Code is built for.
- **G9. "Everything that runs is signed", inside a cell:** a changed copy of `/bin/echo` (one byte appended) in the workspace runs in a cell? The verification spec's rule 15 says nothing is checked in a cell. On the host the same file is refused (control: G0). PASS for the option's claim only if the cell refuses it.
- **G10. Self-update and persistence:** whether either agent updates itself or starts a background service; whether the cell user can replace the agent's installed files.

## Positive controls
G0's listed program on the host; the same user ID outside the cell (G3c, G3d); root (G3a, G3e); an OpenBSD program in the same cell (G8).

## What cannot be tested here, and why
- Anything that needs a model provider or the network: no network device in the guest, and no credential anywhere.
- Decision R's workspace file system and egress proxy do not exist on the image.
