# Trial r11-no-wxallowed: results

Implementation: commit 871044f (install.site strips wxallowed from every fstab line).
Run on 2026-12-06. Method: the trial's alpha image was changed in a `--single-user --persist`
session by running the committed awk block (extracted verbatim from install.site) on
`/etc/fstab`; no image was built. `/etc/fstab` is not immutable (flags `-`) and is not on
the release list (0 manifest entries), so the image stays consistent. The same block run on
the host on the guest's old fstab gives a byte-identical file (`build/trials/r11-no-wxallowed/notes/runs/host-awk-check.log`).
Only line changed: `/usr/local ffs rw,wxallowed,nodev` became `rw,nodev`.

Raw log (guest output): `build/trials/r11-no-wxallowed/notes/runs/wx-run.log` (L = this file below).
Baseline: `build/trials/r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`.

| Test | Result | New image (evidence) | Baseline |
|---|---|---|---|
| WX-0 | PASS | multi-user: no mount has wxallowed (L:134, L:138) | /usr/local wxallowed (baseline:41) |
| WX-1 | PASS | WXNEEDED probe in /usr/local refused, kern.wxabort=0 (L:64, L:72) | allowed (baseline:172) |
| WX-2 | PASS | control: after `mount -u -o wxallowed` the same probe is allowed (L:84, L:88); unmarked probe refused on both (L:78, L:94) | as expected |
| WX-3 | FAIL | root at securelevel 2: `mount -u -o wxallowed /usr/local` exit 0 and the mount shows wxallowed (L:139, L:142, L:143). The WXNEEDED probe was then stopped only by load-time verification ("Operation not permitted", not the W|X refusal "Not supported"; L:145) | not run |
| WX-4 | PASS | 0 of 743 release ELF files ask for wxallowed (`build/trials/r11-no-wxallowed/build/release/report/mitigations.txt` lines 1-3: 10 findings, all "not position-independent"); the image boots multi-user with fstab free of wxallowed (L:147) | - |

## Rubric
- **Security:** removes the only W|X-permitting mount; but WX-3 shows root at securelevel 2
  can put it back with one remount. What then holds is load-time verification (an unlisted
  WXNEEDED program cannot run), not this option. A listed WXNEEDED program would get W|X.
- **Soundness:** the edit is field-wise, fails closed, and covers any layout. Not run inside
  the installer itself (hand-applied, shown identical).
- **Fitness:** nothing in base needs wxallowed. Packages that need WXNEEDED (Node, JITs) must
  get it in a cell's workspace (decision R).

**Recommendation:** adopt. Close the remount gap separately (a kernel check refusing
`MNT_WXALLOWED` updates above securelevel 1, or rely on and test load-time verification).
