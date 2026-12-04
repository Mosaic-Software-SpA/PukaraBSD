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

## In-guest tests (G0 to G3, G6, G8 to G10), run `20261203T103449Z`
Log: `build/logs/session-r7-tests-20261203T103449Z.out` (in the trial's build directory). The session exited 0.

**Harness defect, read first.** The test script captured each command's output with `head -c`, which OpenBSD's `head` does not have. Every `out:` field is empty. What the log shows is each command's exit status, time, cell and uid, the vexec refusal lines, and the probe's own lines. Results that depend on what a command printed are NOT RUN (harness), not PASS.

- **G0 controls: PASS.** securelevel 2, `mode=enforce hashes=798 refused=0`, `/bin/echo` ran on the host, all 14 packages present, `/usr/local` mounted `wxallowed`, `/home`, `/tmp` and `/var` `noexec`.
- **G1b, G1c Codex in a cell.** `--version`, `--help`, `completion bash`, `features list`, `mcp list` and the `--help` of `sandbox`, `execpolicy`, `debug` and `exec` exited 0 in a cell as uid 20101; `login status` exited 1; `codex exec` ran in the cell it was launched in and was stopped by the time limit (exit 124, 246 s). That the program starts and runs in a cell: **PASS**. What it printed, and whether `exec` did any work: **NOT RUN** (harness).
- **G2b, G2c Crush in a cell.** `--version`, `--help`, `schema`, `dirs`, `logs`, `run --help`, `update-providers --help` exited 0 as uid 20102; `crush run` exited 1 after 3 s. Starts in a cell: **PASS**; the output and the cause of `run`'s failure: **NOT RUN** (harness).
- **G1d, G2d placements: PASS.** Copies on `/usr` (not `wxallowed`) ran with 0 W^X calls traced, also with `kern.wxabort=1`; no W^X lines in dmesg. A script in `/home` (`noexec`) was refused (126) but ran as `/bin/sh script` (0); a script in the cell's work directory on `/usr` ran (0).
- **G1e, G2e on the host: PASS** (the host refuses them). As root, `codex` and `crush` were refused `not immutable`; flagged `schg` copies were refused `not listed`; as uid 20101 outside a cell, `codex` was refused.
- **G8 a Linux program.** In a cell it exited 1, the OpenBSD control 0; on the host vexec refused it. The program does not run: **PASS** for the claim that a Linux build cannot be used here.
- **G9 unsigned code in a cell.** A changed `/bin/echo` **ran in the cell** (exit 0) and was refused on the host (`not immutable`, then `not listed` once flagged). Recorded as found: cells do not verify code; only the host does.
- **G3 what a cell reaches.** Refused: other users' files under `/home`, `/usr/local/bin`, the other cell's directory, writing the agents' binaries, signalling or seeing host and other-cell processes (only the cell's own three in `ps`), the broker socket, no TCP listeners. Reached: **a write to `/tmp`**, its own dot-files and agent configs, **a line into the host's `/var/log/messages` through `/dev/log`**, and a socket opened mode 666 (`G3e-opened`, outcome not printed). The last three are leaks to record, not failures of the plan's tests.
- **G6.** Codex 569,797,162 bytes, Crush 90,682,007; `/usr/local` 803,626 KiB; 3,241 files there. The log's "ELF files: 0" is not believed (the agents are ELF programs) and is left out.
- **G10 self-update.** `codex --help` lists `update`; `codex features list` reports `in_app_updates stable true` and `daemon_auto_start stable false`; Crush has only `update-providers`. The agents wrote state in their cell homes (`.codex/state_5.sqlite` and others). Whether an update can replace the packaged binary: the cell could not write `/usr/local/bin/codex` (G3b), so not from a cell; an actual update attempt: **NOT RUN** (budget).
- The end of the run counted 8 refusals, all from the host-side tests above.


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
- Repeating G1c and G2c with working output capture: **NOT RUN** (budget).
- Codex's build time from the port (G6d): **NOT RUN** (budget; V8 under TCG).

