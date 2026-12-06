# The desktop, option 3 (GNOME or KDE Plasma): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | In a run, a cell had a root service (accounts-daemon) change a user's entry in `/etc/passwd` (H5), which the desktop's own rules allow; by design it also lists native-code runners and adds 5 to 14 root D-Bus services |
| Ease of implementation | 1 | GNOME was installed, listed and flagged on the third run, but its session never started (the run hung and was stopped); Plasma ran out of memory |
| Ease of maintenance | 1 | 367 to 426 packages to verify, list and flag each release, a disk layout change, and 5 to 14 root services and 36 to 42 polkit actions to review each time |

## Evidence

- Security: `partb-gnome/session.log:143` (`passwd after: desk:changed-from-cell-19`), control at line 145; H3 `partb-gnome/session.log:32,35`; static: `measure/gnome-wxneeded.txt`, `measure/*-services.txt`, `measure/*-bus-policy.txt` (static, from signed packages); H6 BLOCKED (hung). The rating is 1 because the gap is in the method (a general desktop's own runtimes), not in this code.
- Implementation: `partb-gnome/finish.log:8` (`check-immutable exit 0`), `partb-gnome/session.log:161` (last line: hung in H6); `partb/pkg_add.log` (Plasma, out of memory after 72 of 427 packages); `partb-gnome/pkg_add.log` line 1988 (`Adding gnome-49p8`), line 4 (`Can't find updatedb-0p0`), lines 1989 to 1998 (`ld.so: ... can't load library 'libfontconfig.so.14.1'`).
- Size (`trial-metrics desk-heavy`): openbsd-patch +0, image +0, tools +0, build +1,956, docs +10,822 lines; 18 commits.

## Faults hit in the trial

1. `pkg_add` ran out of memory in single-user mode (3 Dec): `ulimit -d` must be raised. Fixed for the second run.
2. `/usr/local` (2.2 GB free) is too small for either desktop: moved onto the empty `/usr/obj` (8.1 GB) in the install boot.
3. The package disk lacked `updatedb`, so `quirks` was not installed and `pkg_add` exited 1.
4. X sets extracted by hand in single-user mode need `ldconfig -m /usr/X11R6/lib`; without it four install-time commands could not load `libfontconfig`, `libfontenc`, `libfreetype`.
5. `fetch-packages.py` writes through a symlink into the shared build, and `signify` refuses symlinks: worked around in the trial only.
7. The resumed inventory saw 117,584 changed files: device numbers changed across boots, so 922 unchanged base files were re-listed (harmless, same hashes).
8. H6 (`python3.14` as the desktop user) hung for 23 minutes and had to be killed; `session.py` gives it 1,800 s, more than the run's limit.
6. The session scripts were written for Plasma and had to be adapted for GNOME (xenodm `.xsession`, login class, process names).

## Not rated from runs

W3 (the GNOME session, screenshot, graphics device) was not reached; W4 to W9 not run. H2, H3 passed and H5 failed in a run, so the security rating now rests on a run.
