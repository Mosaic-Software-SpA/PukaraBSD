# R4, option 1 (staged, applied at boot): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Every decisive attack by root was refused at boot; d10, K8 and the write-cache case not run; the boot-path gap is the alpha's |
| Ease of implementation | 3 | 674 image lines and 298 build lines; four runs, two tool bugs and several driver faults fixed |
| Ease of maintenance | 2 | Inserts an apply step into OpenBSD's `/etc/rc` at each release, and a release key to guard |

## How secure the method is
- Held: forged signature at staging (U3a), bundle altered after staging (U3b), wrong-key bundle planted in staging (U3d), link redirects d1 to d9, d11, d12 (results.md, section 4).
- Held: replay and downgrade (U5); flagged files refuse cp, mv, ln, chflags, rm with a positive control (U3c).
- Held: power cuts K1 to K7 each end at one whole release.
- Not run: d10 and K8 (driver faults); the volatile write cache is BLOCKED.
- Gap shared by all options: `rc.securelevel`, `/etc/rc` and `/` are not flagged on the alpha (L1 to L3).
- Weakness: one key signs lists, bundles and set manifests; only the parsers keep them apart.
- Evidence: opt1-staged/results.md and r4-update-path/comparison.md on alpha.

## How easy it was to implement
- Size: openbsd-patch +0 -0; image +674 -0; tools +0 -0; build +298 -1; docs +1204 (13 commits).
- Fault (option's): `realdir` overwrote the loop variable of `unflag_dirs`, so every genuine apply was refused (6b1214d).
- Fault (option's): `chflags` needed `--` before the flags operand (104feba).
- Fault (option's): pkr-update was not mode 0755 (32cba1e); a kernel update needed a second boot (af8b805).
- Fault (test's): a run against the old image went unnoticed; set aside as invalid.
- Fault (test's): an `mv` prompt on a tty hung the driver; d3b target kept in `/var/tmp`.
- Fault (test's): d10 reference hash in `/var/tmp`; K7 `head -1`; K8 `tail` not found in single-user mode.
- Still not working: d10 and K8 not rerun; no U6 timing series.
- One cycle: image build plus seq and u4 runs, about 30 minutes per run in the notes (postfix3 03:37 to postfix4 04:05).

## How easy it is to maintain
- Patch to OpenBSD's own files: none under `patches/`, but `make-release.py` inserts the apply step into `/etc/rc`.
- Own code that ships: about 674 lines, mostly `pkr-update` (662 lines).
- Per release: build and sign a bundle; the insertion into `/etc/rc` must still fit.
- Per machine: nothing extra; no second partition; most updates take one boot, a kernel update two.
- Keys: the release signing key, built into the tool.
- Breaks without notice: a change to `/etc/rc` order or text; the seq and u4 drivers would catch it if run.
- Automated test: yes, driver seq.py and u4.py, not yet in a release step.
