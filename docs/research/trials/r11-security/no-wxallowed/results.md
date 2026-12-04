# Trial r11-no-wxallowed: results

Implementation: commit 871044f (install.site strips wxallowed from fstab;
committed during this write-up from uncommitted work). Not built or
booted; no progress.md. Baseline: `../r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`.

| Test | New image | Baseline |
|---|---|---|
| WX-0 | NOT RUN (budget) | /usr/local mounted wxallowed |
| WX-1 | NOT RUN (budget) | WXNEEDED probe in /usr/local: W|X allowed; elsewhere refused |
| WX-2, WX-3, WX-4 | NOT RUN (budget) | not run |

## Rubric (static)
- **Security:** removes the only W|X-permitting mount shown in baseline.
- **Soundness:** awk edits field 4 only and fails closed if mktemp fails;
  unverified whether WX-3 (remount at securelevel 2) is blocked.
- **Fitness:** may break packages that need WXNEEDED; acceptable for the alpha.

**Recommendation:** adopt with changes: run WX-0..4 on a built image first.
