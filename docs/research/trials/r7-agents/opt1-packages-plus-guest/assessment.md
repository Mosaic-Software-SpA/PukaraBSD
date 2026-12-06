# R7, option 1 (packages in cells, plus a Linux guest): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | The Linux guest loses every cell rule by design (analysis); unsigned code ran in a cell |
| Ease of implementation | 1 | The guest half is BLOCKED: vmm does not attach under QEMU's software emulation |
| Ease of maintenance | 2 | Manual work per package (Codex carries 75 port patches) plus a guest image to keep |

## How secure the method is
- Package half, run `20261203T103448Z`:
  - The host refused codex and crush as root (not immutable, not listed) (results.md, G1e).
  - A cell reached none of: other users' files, other cells, the broker socket, host processes (G3, line 28).
  - A changed `/bin/echo` ran inside a cell; only the host verifies code (G9, line 27).
  - Installing dbus added a system user and files under `/etc` on the host.
  - Many outputs are empty: the harness used `head -c`, which OpenBSD lacks.
- Guest half: BLOCKED, no run (G4a, G4c, line 47).
- By analysis, a Linux guest has none of the fifteen cell rules, no load-time verification, no pledge ceiling (G5a, line 54).
- Rated 1 because the guest takes away the cell layer by design.

## How easy it was to implement
- Size: tools +296, build +794, docs +477; no openbsd-patch, no image files.
- Fault: install run 1 failed: dbus needed the X set, pkg_add ran out of memory. The option's; fixed with a larger data limit and xbase80 added as a deviation (`a4f422c`).
- Fault: a key in the CPUID probe was wrong. The test's (`ba0d6b2`).
- Fault: output capture used `head -c`. The test's; not rerun.
- Still not working: the Linux guest (G4b, G4c BLOCKED); Codex's build from the port NOT RUN.
- Rated 1 because the decisive part, the guest, never ran.
- One install: about 111 s in the guest.

## How easy it is to maintain
- Patch to OpenBSD's own files: none in base; the Codex port carries 75 patches, Crush none (G6d, line 66).
- Own code that ships: launcher, installer and guest launcher (tools +296).
- Work repeated: update and pin about 1,300 source files per agent per update; keep a Linux guest image.
- Keys or secrets added: none yet; re-signing packages would add one.
- Breaks without notice: vendor self-update features (G10); vmm behaviour, untested.
- Automated test: partly; the guest tests cannot run on the build host.
