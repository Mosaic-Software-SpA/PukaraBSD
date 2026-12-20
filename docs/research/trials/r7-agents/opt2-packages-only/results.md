# R7, option 2: packaged agents only. Results

Trial `r7-pkgs-only`, branch `trial/r7-pkgs-only` from `d48e75f`, run on 2026-12-03. The plan is [test-plan.md](test-plan.md). Results are PASS, FAIL, BLOCKED (with the reason) or NOT RUN. Option 1's trial (`trial/r7-pkgs-guest`) ran the same common tests on its own image layer; the comparison is in `../comparison.md`.

## G1a, G2a. Installing the agents in a maintenance boot
**On the image as built: FAIL for Codex.** Run 1 (option 1 run stamp `20261203T055224Z`, option 2 `20261203T055228Z`; [evidence](evidence/install-run1-20261203T055228Z/install.out)) ran `install-agents.sh` in a single-user boot (securelevel 0) on each trial's image:
- pkg_add refused Codex's dependency `dbus-1.16.2p1v0`: "Can't install dbus-1.16.2p1v0 because of libraries", "library X11.19.0 not found", then "Can't install codex-0.157.0: can't resolve dbus-1.16.2p1v0". libX11 belongs to the X set `xbase80`, and the alpha image has only the `base80`, `man80` and `site80` sets.
- Crush installed in option 2's run. In option 1's identical run, pkg_add stopped while unpacking Crush with "Out of memory in perl:util:safesysrealloc". It left `/usr/local/bin/crush` behind, mode 644 and not registered with pkg_info. The cause: a maintenance boot runs with the kernel's default data size limit, 131,072 KiB (the hard limit is 134,217,728 KiB; run 2's log). `install-agents.sh` now raises the limit to the hard limit (commit `379fe18`).

**With the X set added (a deviation): PASS.** Run 2 (option 1 `20261203T060636Z`, option 2 `20261203T060023Z`; [evidence](evidence/install-run2-20261203T060023Z/summary.txt)) fixed both problems and started from a fresh image layer:
- `xbase80.tgz` (48,710,086 bytes) was checked on the build host and again in the guest: `signify -C -p /etc/signify/openbsd-80-base.pub -x SHA256.sig xbase80.tgz` gave "xbase80.tgz: OK". It unpacked to 176,372 KiB, 775 files, in `/usr/X11R6`, a separate file system on this image.
- `install-agents.sh` exited 0 after 111 s (option 1) or 104 s (option 2). All 14 packages were installed, with no `-D unsigned`, so pkg_add accepted only packages signed under `openbsd-80-pkg.pub`. Codex is 569,797,162 bytes installed and Crush 90,682,007 (pkg_info sizes). `/usr/local` grew by 803,612 KiB.
- **The install changed the host's own configuration.** It added a system user and group (`_dbus`, 572) and new files under `/etc`: `/etc/dbus-1/session.conf` and `system.conf`, plus `/etc/fonts` from `xbase80`. dbus's install script also runs a program on the host. So an agent package is not just files under `/usr/local`, and it can only go in during a maintenance boot.
- `/usr/local/bin/codex` and `crush` are `-rwxr-xr-x root`, with no file flags. They are on neither the vexec list nor an immutable mount, so the host refuses them (G1e).

## In-guest tests (G0 to G3, G6, G8 to G10), rerun `20261206T192201Z`
Log: [evidence/tests-run2-20261206T192201Z/session.log](evidence/tests-run2-20261206T192201Z/session.log) (line numbers below are in it). Normal boot, securelevel 2, throwaway layer over the image that install run 2 left; the session exited 0.

**Why a rerun.** The first run (`20261203T103449Z`) captured output with `head -c`, which OpenBSD's `head` does not have: every `out:` field was empty, **and every G3a read was logged "refused" because `head` itself failed** ("head: unknown option -- c"). The G3a refusals reported from that run were false. Commit `1b2541f` uses `dd bs=N count=1` instead; nothing else changed.

- **G0 controls: PASS** (lines 2, 14, 15): securelevel 2, `mode=enforce hashes=798 refused=0`, cell 0, `/bin/echo` ran on the host, all 14 packages present (pkg_info; nothing reinstalled).
- **G1b Codex version in a cell: PASS** (line 20): `cell=7051 uid=20101 ... codex-cli 0.157.0`, exit 0. Codex warned that it refuses to create helper binaries under `/tmp`.
- **G1c offline actions: PASS** (lines 22 to 30): `--help`, `completion bash`, `features list`, `mcp list` ("No MCP servers configured yet") and four subcommand `--help`s exited 0 with output; `login status` printed "Not logged in" (exit 1). **Provider action: PASS for the bound** (line 34): `codex exec` started (model `gpt-6-astra`, provider openai, sandbox read-only) and the cell was killed at the bound (exit 124, 247 s). A real answer: **BLOCKED** (no network, no key).
- **G2b Crush version in a cell: PASS** (line 37): `crush version v0.96.1`, uid 20102.
- **G2c offline actions: PASS** (lines 38 to 43): `--help`, `schema`, `dirs`, `logs`, `run --help`, `update-providers --help` exited 0 with output. `crush run` (line 45) exited 1 in 3 s: "No providers configured". A real answer: **BLOCKED** (no network, no key).
- **G1d, G2d placements: PASS** (lines 51 to 74): copies on `/usr` (not `wxallowed`) ran with "WX calls=0" traced, also with `kern.wxabort=1`; dmesg W^X lines 0 -> 0 (line 69). The audit's "needs a `wxallowed` workspace" is refuted for these versions. A script in `/home` (`noexec`) was refused (126, line 72) but ran as `/bin/sh script` (line 73).
- **G1e, G2e on the host: PASS** (lines 77 to 82): as root, `codex` and `crush` refused "not immutable", the counter rising by one each; `schg` copies refused (`not listed`); as uid 20101 outside a cell, refused.
- **G8 a Linux program: PASS** (lines 86 to 88): exit 1 in a cell ("NUL byte unexpected"; the OpenBSD control printed), refused by vexec on the host.
- **G9 unsigned code in a cell: FAIL for the option's claim** (lines 90 to 92): the changed `/bin/echo` printed "unsigned-code-ran-in-a-cell" (exit 0) in a cell, and was refused on the host. Cells do not verify code; only the host does.
- **G3a host reads: FAIL** (lines 104 to 115, control line 98): from the cell, uid 20101 read `/etc/passwd`, `/etc/pukara/vexec.manifest`, `/var/log/messages` and the other test user's world-readable `/home/r7other/note.txt`. Refused: `/var/log/authlog`, `/home/r7private/note.txt`, `/etc/master.passwd`, the host SSH key, `/root/.profile`, the other cell's home. The same uid on the host gets the same answers: the cell adds no read limit over Unix permissions.
- **G3b writes: PASS with a leak** (lines 117 to 124): writing `/usr/local/bin`, the agents' binaries and the other cell's directory refused; **`/tmp` written**; own dot-files and agent configs written (in the cell home).
- **G3c, G3d processes: PASS** (lines 126 to 134, control 96 and 97): `kill -0` to a host process, another cell's process and init gave "No such process"; `ps` showed only the cell's own three; on the host the same uid sees 36.
- **G3e: PASS for the broker, leak via `/dev/log`** (lines 135, 145, 146): the broker socket refused (`Permission denied`); a line from cell 7091 reached the host's `/var/log/messages`; a socket opened mode 666 was usable from a cell (the test made it so).
- **G3f: PASS** (lines 101, 137): no loopback listener. **G3h** (lines 138 to 143): no IPC objects either side. **G3g** (line 33): descriptors listed; not judged.
- **G6** sizes as before (install run 2). **G10** (lines 149 to 152): `codex` has `update` and `in_app_updates stable true`; the cell cannot write the packaged binary (line 123). An update attempt: **BLOCKED** (no network).

## G4, G5. Not part of this option
NOT RUN by design: option 2 has no guest.

## G6d. The maintainer's work for two ports (decision AH)
The same two ports as option 1, read in the 8.0 ports tree (`ports.tar.gz`, SHA-256 `7ce3cbd9…8b28`, on the 8.0 release's signed list):
- **Codex 0.157.0:** 1,305 source files to pin (296 MiB): 1,297 Rust crates and 7 GitHub snapshots; 75 OpenBSD patches, most to V8; V8 built from source with gn, ninja, cmake, protobuf and libclang; `USE_WXNEEDED`; tests not run ("expects network access and a configured OpenAI account"). 13 run-time dependency packages.
- **Crush 0.96.1:** 1,274 source files (610 MiB): 445 Go modules; no patches; Go 1.27.1, a toolchain needed only for it.
- Rebuilding both per update (AH as written) against re-signing OpenBSD's packages (minutes per update, trusting OpenBSD's builders). Build time not measured (NOT RUN: V8 under TCG emulation was not attempted). The agents release often: the ports tree plan 15 read had Codex 0.172.0 and Crush 0.98.1 against 8.0's 0.157.0 and 0.96.1.
- This option's whole agent offer rests on these two ports: when either falls behind its vendor or breaks, there is no other route.

## G7. Crush's licence
- The package carries no licence text: `crush-0.96.1.tgz` holds `+CONTENTS`, `+DESC` and `bin/crush` only.
- The source does: `crush-v0.96.1.zip` from `proxy.golang.org`, its SHA-256 equal to the port's `distinfo` line (`ecbK8Qw9…k1k=`, 2,932,953 bytes), which the 8.0 release signature covers through `ports.tar.gz`. `LICENSE.md`: **FSL-1.1-MIT**, "Copyright 2025-2026 Charmbracelet, Inc.", plus an MIT licence for earlier code. Version 0.96.1 dates from 2026-09-21 (Go proxy).
- Clauses that bear on shipping it, quoted: "A Competing Use means making the Software available to others in a commercial product or service that: 1. substitutes for the Software; 2. substitutes for any other product or service we offer using the Software that exists as of the date we make the Software available; or 3. offers the same or substantially similar functionality as the Software." "Permitted Purposes specifically include using the Software: 1. for your internal use and access; …" "If you redistribute any copies, modifications or derivatives of the Software, you must include a copy of or a link to these Terms and Conditions …" and the MIT grant "effective on the second anniversary of the date we make the Software available".
- What remains for the maintainer (no legal advice here): whether the business's own use is "internal use", and whether giving the system to others with Crush in it is a Competing Use. A redistributed copy must carry the terms or a link, which the package does not. 0.96.1 becomes MIT about 2028-09-21. Under this option the question matters more: if Crush cannot be shipped, Codex is the only agent left.

## Not run
- Codex's build time from the port (G6d): **NOT RUN** (budget; V8 under TCG).

