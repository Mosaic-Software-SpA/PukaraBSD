# R4 option 3, "Flags on a subset only": results

Written 2026-12-04 from the logs only. Log paths are relative to the trial
directory (`build/trials/r4-subset`).

## The baseline does not enforce

- Setup/conversion (`build/logs/abdrive-s3-setup-20261203T104352Z.txt`):
  `pkr-site convert` reports `/usr/pukara` read-only, site release 0. After
  the reboot: `kern.securelevel=2` but `mode=off hashes=0 refused=0`.
  `check-immutable.sh` lists 7 missing files under
  `/usr/pukara/share/tests/` and exits rc=1. `/etc/pukara/vexec.manifest` and
  `.sig` are symlinks into `/usr/pukara/site/current/`.
- Last run (`build/logs/session-20261204T193637Z-t3-1.console.log`, lines
  137-138): `signify: can't open /etc/pukara/vexec.manifest for reading: Too
  many levels of symbolic links`, then `THE VERIFICATION LIST DOES NOT VERIFY;
  NOTHING IS ENFORCED`.

## The last run (t3) did not finish

`build/logs/t3.out` and `build/logs/abdrive-t3-20261204T193637Z.txt` stop at
19:36:57Z (`root on sd2a`). The console stops at 19:37:10Z, after rc
completed. No test step ran. The logs stop about 80 minutes before the
session restart at about 21:00 UTC and do not show why the driver stopped.

## Per test

| Test | Result | Evidence |
|---|---|---|
| A1 | FAIL: securelevel 2 and `/usr/pukara` read-only, but `mode=off`, and `check-immutable.sh` rc=1 (7 missing). `refused=0` means nothing because nothing is enforced | `build/logs/abdrive-s3-setup-20261203T104352Z.txt` (lines 86-109); t3 console lines 137-138 |
| O3-RW | BLOCKED (A1: verification off) and NOT RUN | none |
| U1 | BLOCKED (A1) and NOT RUN | none |
| U2 | BLOCKED (A1) and NOT RUN | none |
| U3 | BLOCKED (A1) and NOT RUN: with nothing enforced, an attack result would say nothing about the option | none |
| U4 | BLOCKED (A1) and NOT RUN | none |
| U5 | BLOCKED (A1) and NOT RUN | none |
| U6 | NOT RUN | none |
| U7 | BLOCKED (A1) and NOT RUN | none |

## Rubric

- **Security:** fails as built. The system reaches securelevel 2 with
  verification off, so any code runs. The option's own weakness (a running
  root can remount `/usr/pukara` read-write and replace files, with only the
  hash check left) was never tested, because the hash check was not active.
- **Soundness:** fails. Pointing the manifest at `site/current` through
  symlinks breaks signify at boot. The list also names test files the site
  release does not ship.
- **Fitness:** unknown. No update was applied, so there are no figures for
  costs (U6).
