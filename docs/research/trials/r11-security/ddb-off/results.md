# Trial r11-ddb-off: results

Implementation: commit 64b44ef (/etc/sysctl.conf ddb.panic=0,
ddb.console=0; check-sysctl.sh expects both). Not built or booted; no
progress.md. Baseline: `../r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`.

| Test | New image | Baseline |
|---|---|---|
| DO-0 | NOT RUN (budget) | ddb.panic=1, ddb.console=0, securelevel=2 |
| DO-1 | NOT RUN (budget) | ddb.console=1 refused (EPERM); ddb.panic=1 set to same value |
| DO-2 | NOT RUN (budget) | ddb.trigger=1: no ddb at securelevel 2; with console=1 in single-user, ddb> appears |
| DO-3 | NOT RUN (budget) | not run |
| DO-4 | NOT RUN (budget) | panic with ddb.panic=1 stops in ddb (backtrace, --db_more--) |
| DO-5 | NOT RUN (budget) | check-sysctl (new rule) reports WRONG ddb.panic=1 |

## Rubric (static)
- **Security:** the baseline shows a panic lands in ddb, which can read
  the disk key; ddb.panic=0 removes that.
- **Soundness:** two standard sysctls applied at securelevel 0; low risk.
- **Fitness:** loses on-panic debugging, acceptable for production images.

**Recommendation:** adopt (confirm DO-0/DO-4 on the next image).
