# Trial r11-bsd-flags: results

Implementation: commit ad0a558 (boot.files, make-release, install.site,
check-immutable). No new image built or booted; notes/ holds only
tools/prep-inputs.sh, no progress.md. Baseline cases were run inside the
shared R11 baseline session: `../r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`.

| Test | New image | Baseline |
|---|---|---|
| BF-0, BF-3, BF-9 | NOT RUN (budget) | not run |
| BF-1 | NOT RUN (budget) | 0 list lines for /bsd*; /bsd, /bsd.base, /bsd.rd flags 0 |
| BF-2 | NOT RUN (budget) | touch/chmod /bsd succeed at securelevel 2; replaced /bsd boots (BF-2b), no verification |
| BF-4 | NOT RUN (budget) | boot.conf to /bsd.planted boots to login, no verification |
| BF-5 | NOT RUN (budget) | /bsd.upgrade picked by loader, boots to login, no verification |
| BF-6/7/8 | NOT RUN (budget) | reorder_kernel relinks, savecore runs, /bsd.sp absent |

## Rubric (static)
- **Security:** closes a real bypass of load-time verification shown by
  the baseline (kernel swap at securelevel 2).
- **Soundness:** must coexist with reorder_kernel and savecore (BF-6/8);
  untested whether schg on /bsd breaks relinking.
- **Fitness:** small change in existing files.

**Recommendation:** adopt with changes: settle reorder_kernel, then run BF on a new image.
