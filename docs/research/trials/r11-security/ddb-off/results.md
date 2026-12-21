# Trial r11-ddb-off: results

Implementation: commit 64b44ef (`/etc/sysctl.conf` with `ddb.panic=0`,
`ddb.console=0`; `check-sysctl.sh` expects both).

Run on 2026-12-06. No image was built. The file was put on the trial's
alpha image in a `--single-user --persist` session (`ddb-put`). On the
alpha image `/etc/sysctl.conf` did not exist and is not on the
verification list, so no immutable flag or list change was needed (as in
a rebuilt image, where install.site flags only listed files). The tests then
ran on throwaway layers over that image.

Logs (under `build/trials/r11-ddb-off/build/logs/`):
- put: `session-ddb-put-20261206T192107Z.out`
- multi-user boot: `session-20261206T192146Z-r11-new-ddb-b1.console.log`
- single-user panic boot: `session-20261206T192146Z-r11-new-ddb-b2-s.console.log`
- gate: `session-ddb-do5-20261206T193812Z.out`
- baseline (positive control): `build/trials/r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`
  and its `session-20261203T105447Z-r11-baseline-b5-s.console.log`

| Test | New image | Baseline (alpha) |
|---|---|---|
| DO-0 | PASS: `/etc/rc` printed `ddb.panic: 1 -> 0`; after boot ddb.panic=0, ddb.console=0, securelevel=2 (b1 console 129, 171-173) | ddb.panic=1, ddb.console=0, securelevel=2 |
| DO-1 | PASS: as root at securelevel 2, `sysctl ddb.panic=1` and `ddb.console=1` both EPERM; values read back 0, 0 (b1 console 174-176) | ddb.console=1 refused; ddb.panic already 1 |
| DO-2 | PASS: `sysctl ddb.trigger=1` at securelevel 2: no ddb prompt (r11 log `r11-new-ddb-20261206T192146Z.txt`, "[DO-2] ... no ddb") | same; positive control in single-user with console=1 gives `ddb>` |
| DO-3 | NOT RUN (no BREAK through the harness) | not run |
| DO-4 | PASS for the claim: in single-user, `/etc/sysctl.conf` applied, then debugger entered by force (`ddb.console=1; ddb.trigger=1`) and `call panic(version)`: the panic printed, then `syncing disks...`, the reboot path; no ddb prompt (b2-s console 149, 170). Reboot not observed in this run: the guest was stopped at the time limit (see the private upstream note) | panic stops in ddb again: `ddb{1}>` prompt (baseline b5-s console 181, 184) |
| DO-5 | PASS: new check-sysctl.sh exits 0 (`ok: ddb.panic=0`, `ok: ddb.console=0`); positive control: the alpha gate on the same image reports `WRONG: ddb.panic=0, expected 1`, exit 1 (gate .out 13-17) | new gate reports `WRONG: ddb.panic=1` |

## Rubric
- **Security:** a panic no longer leaves the console in the debugger that
  can read the disk key; root at securelevel 2 cannot turn it back on.
  Single-user boot (securelevel 0) can, by design; that user has the console.
- **Soundness:** two standard sysctls in OpenBSD's own file, applied before
  the securelevel rises. One gap: the file is not on the verification list
  or immutable, so root at securelevel 2 could edit it for the next boot
  (only takes effect after a reboot; other unlisted `/etc` files share this).
- **Fitness:** loses on-panic debugging; fine for production images.

**Recommendation:** adopt. Consider listing `/etc/sysctl.conf` with the
other boot-time configuration files.
