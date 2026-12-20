# Trial r11-no-wxallowed: test plan

Written on 2026-12-03, before the implementation, on branch `trial/r11-no-wxallowed` made from the alpha commit `d48e75f`.

## The item, in the audit's words
Third audit, section 5, R11: "keep `wxallowed` off every file system the host runs from". Section 4.3: "The installer adds `wxallowed` to whichever file system holds `/usr/local` (`install.sub`, lines 3312 to 3315)"; "It lands on `/usr`, or on `/`, when `/usr/local` is not separate. Plan 26 says never on the host." The alpha image mounts `/usr/local` `wxallowed`.

## What it must achieve
1. No file system of the installed system is mounted `wxallowed`, whatever layout the installer chose.
2. A program marked `WXNEEDED` cannot get writable and executable memory from any file system of the host.
3. Nothing in the base system needs `wxallowed`; the image boots and its boot test passes.

## Design to be tested
`install.site` removes the option `wxallowed` from every line of `/etc/fstab` (not only `/usr/local`, so that `/usr` or `/` are covered when `/usr/local` is not separate), with the same field-wise `awk` edit it already uses to add `noexec`, and prints the lines it changed.

Alternatives considered:
| Option | For | Against |
|---|---|---|
| **remove it in `install.site` (chosen)** | one place, any layout; no ramdisk change | the installer still writes it first |
| change `install.sub` in the ramdisk (`jobs/ramdisk.sh`) | never written | a fifth line in the ramdisk's checked edit; the same result |
| keep it, rely on load-time verification (no `WXNEEDED` program is listed) | nothing to change | run-time code generation is outside verification; Plan 26 says never |

A `wxallowed` file system for programs that need it (Codex, Node) belongs in a cell's workspace (decision R), not here. Root at securelevel 2 may still be able to remount with `wxallowed`; that is measured (WX-3), and load-time verification is what keeps unlisted `WXNEEDED` programs from running.

## Environment
- A W|X probe built in the builder guest from a 20-line C file (`mmap` of one page `PROT_READ|PROT_WRITE|PROT_EXEC`), twice: with `-Wl,-z,wxneeded` (`readelf` shows `OPENBSD_WXNEED`) and without. Hashes kept in the results.
- Baseline: the alpha image. New: the alpha image with `/etc/fstab` edited in single-user mode by the same `awk` program as `install.site` (faithful: the rebuilt image differs only in that file); the `install.site` change itself is checked on the host with the alpha's `fstab` as input.
- The probe is not on the list, so load-time verification refuses it at securelevel 2. The W|X cases therefore run in single-user mode (securelevel 0, verification off), after `mount -a`, which mounts with the options of `/etc/fstab`.

## Test cases (baseline and new)
- **WX-0.** `mount` after a normal boot: which file systems carry `wxallowed` (baseline: `/usr/local`; new: none).
- **WX-1.** The `WXNEEDED` probe from `/usr/local`: baseline allowed; new refused ("Operation not supported", `kern.wxabort=0`).
- **WX-2 (positive controls).** New: `mount -u -o wxallowed /usr/local`, the same probe is allowed; the probe without the marker is refused on every file system, `wxallowed` or not.
- **WX-3.** At securelevel 2 in multi-user: does `mount -u -o wxallowed /usr/local` succeed? (Measured, both.)
- **WX-4.** Nothing in base needs it: the release's ELF scan (`make-release.py`, `report/mitigations.txt`) counts the files asking for `wxallowed`; and the image boots to `login:` with no `wxallowed` mount, its gates passing.

## What this trial cannot test
- Node or Codex themselves (not fetched; the probe tests the same kernel check).
- The rebuilt image's `install.site` run inside the installer (see Environment).
