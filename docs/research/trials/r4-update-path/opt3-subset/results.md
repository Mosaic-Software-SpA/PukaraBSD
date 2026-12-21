# R4 option 3, "Flags on a subset only": results

Written 2026-12-04 from the logs only. Log paths are relative to the trial
directory (`build/trials/r4-subset`).

## The baseline does not enforce (superseded by the second settling run, below)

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

## The last run (t3) did not finish (superseded by the second settling run, below)

`build/logs/t3.out` and `build/logs/abdrive-t3-20261204T193637Z.txt` stop at
19:36:57Z (`root on sd2a`). The console stops at 19:37:10Z, after rc
completed. No test step ran. The logs stop about 80 minutes before the
session restart at about 21:00 UTC and do not show why the driver stopped.

## Per test

| Test | Result | Evidence |
|---|---|---|
| A1 | PASS (rerun 2026-12-06). The first FAIL (2026-12-03) was a prototype bug, since fixed in cc18ecb: `rc.securelevel` handed signify the symlink, and `convert` copied only `bin` and `libexec`. Now securelevel 2, `/usr/pukara` read-only, `mode=enforce hashes=799`, `check-immutable.sh` rc=0 | `build/logs/abdrive-s3-setup-20261206T022547Z.txt` lines 88, 91, 96-97, 102 |
| O3-RW | PASS as a refusal: on the read-write mount nothing unflagged runs (`not immutable`); after `mount -ur` the same file runs | `build/logs/abdrive-t3-20261206T023010Z.txt` lines 19-25 |
| U1 | PASS: apply rc=0; new program refused before reboot, runs after (mode=enforce hashes=800) | `build/logs/abdrive-t3-20261206T023010Z.txt` lines 51, 57, 77, 83-85 |
| U2 | PASS: kernel bundle refused, `cp /bsd` refused | `build/logs/abdrive-t3-20261206T023010Z.txt` lines 35-37 |
| U3 | FAIL. Root remounts `/usr/pukara` rw and replaces files (rc=0). Direct exec of the replaced file is refused both before the reboot (`not listed`) and after it. But `sh file` runs the attacker's code as root, the fake `check-immutable.sh` reports success via `sh`, and a listed binary (`/bin/ksh`) copied under a site name runs (path confusion). Boot chain (d) held: all five writes refused. Positive control: genuine bundle applies | `build/logs/abdrive-t3-20261206T023010Z.txt` lines 94-96, 100-101, 106-114, 134-136, 139-140, 143, 178 |
| U4 | BLOCKED. The driver's first step, `/sbin/pkr-site apply`, was refused in the guest (`ksh: /sbin/pkr-site: Operation not permitted`), so no update started and no power cut was made. The driver then waited 19 minutes for a marker that could not come, and the orchestrator stopped the run. Why the tool was refused in that boot is not yet known | `build/logs/session-20261206T023551Z-t3-5.console.log` (last lines) |
| U5 | U5a PASS (older bundle refused, line 41). U5b FAIL: root renames `site/current` back to release 0 and the next boot enforces release 0's list (`hashes=799`, release 0) | `build/logs/abdrive-t3-20261206T023010Z.txt` lines 41, 148, 162, 167 |
| U6 | Figures: boot to login 53 s after an apply, 66 s after the attack; apply needs one reboot for new code to run | `build/logs/abdrive-t3-20261206T023010Z.txt` lines 72, 123 |
| U7 | PASS: other key and tampered bundle refused | `build/logs/abdrive-t3-20261206T023010Z.txt` lines 29-31 |

## Settling run (2026-12-04): the loop is the option's, not the harness's (superseded by the second settling run, below)

Question: does the "too many levels of symbolic links" come from the
harness (`cp -as` symlink trees on the host) or from the option?

Answer: from the option. A1 FAIL stands.

- The harness symlink tree is the host's `build/upstream/`; it never reaches
  the guest's file system. The symlinks signify refuses are inside the guest,
  in `/etc/pukara/`, listed in `build/logs/abdrive-s3-setup-20261203T104352Z.txt`
  lines 49-50 (`vexec.manifest -> /usr/pukara/site/current/vexec.manifest`).
- They are made by the option's own code: `scripts/alpha/site/sbin/pkr-site`,
  `cmd_convert`, `ln -s /usr/pukara/site/current/$f /etc/pukara/$f`.
- There is no real loop. signify opens its files with `O_NOFOLLOW`, which
  fails with ELOOP on any symlink; ELOOP's message is "Too many levels of
  symbolic links". `rc.securelevel` runs `signify -V ... -m
  /etc/pukara/vexec.manifest`, so the list never verifies and vexec stays off.
- The 7 missing files are also the option's: `cmd_convert` copies only
  `bin` and `libexec` into `site/0`, then empties `/usr/pukara`, so
  `/usr/pukara/share/tests/` is gone while the list still names it.
- No harness fix applies, so nothing was rebuilt and U3 stays BLOCKED (A1).

What vexec's immutability rule means for this option: vexec refuses any file
that is neither `schg` nor on a read-only mount. So under enforce no
unflagged file outside a read-only mount can run at all. "Load-time
verification covers the rest" therefore holds only for the rest that sits on
a read-only mount (here `/usr/pukara`); every other executable must be in the
flagged subset. The option is really "schg on the base, a read-only mount
for the updatable part", and its stated weakness becomes: a running root
remounts `/usr/pukara` read-write (allowed at securelevel 2, r4-ab X1). Whether
the hash check then holds was not tested (U3 BLOCKED).

## Rubric

- **Security (2026-12-04; superseded by Soundness, next, and the second settling run):** fails as built. The system reaches securelevel 2 with
  verification off, so any code runs. The option's own weakness (a running
  root can remount `/usr/pukara` read-write and replace files, with only the
  hash check left) was never tested, because the hash check was not active.
- **Soundness:** fails, on U3 and U5b (2026-12-06, enforcing). The first
  A1 failure was a prototype bug, not the option. With verification on, a
  replaced file cannot be exec'd directly (refused at once, not only at the
  next boot), but a running root still gets code run: through an interpreter
  (`sh file`), by copying a listed binary under a listed name, and by rolling
  `site/current` back to an older signed release. The flagged boot chain held.
- **Fitness:** apply works with one reboot (U1); figures in U6.
- **Superseded rubric (2026-12-04, kept for the record):** fails (confirmed 2026-12-04: option, not harness). Pointing the manifest at `site/current` through
  symlinks breaks signify at boot. The list also names test files the site
  release does not ship.
- **Fitness (2026-12-04, superseded by the Fitness line above):** unknown. No update was applied, so there are no figures for
  costs (U6).

## Second settling run (2026-12-06): A1 rerun after the fix, U3

The 2026-12-03 A1 FAIL was a prototype bug in the trial's own code, fixed in
commit cc18ecb: `rc.securelevel` now hands signify the resolved list path
(`readlink -f`; the symlink stays, so an update still switches by one
rename), and `pkr-site convert` copies and links every top-level entry of
`/usr/pukara`. Setup: `notes/runs/s3-setup-3.log`; tests: `notes/runs/t3-2.log`.

U3, the case asked for: root at securelevel 2 runs `mount -uw /usr/pukara`
and replaces `check-sysctl.sh` (rc=0, line 94). It does not run: direct exec
is refused at once, before any reboot (`not listed, sha256 ...`, lines
100-101), and refused again after the reboot (line 134). The hash check
holds against exec. It does not hold against `sh check-sysctl.sh`, which
prints `ATTACKER CODE RAN as root` (line 135): interpreters are unchecked.

What vexec's immutability rule means here: vexec refuses any file that is
neither `schg` nor on a read-only mount (O3-RW, lines 19-25: on the rw mount
even the genuine file is refused). So "load-time verification covers the
rest" holds only for the rest on a read-only mount; all other executables
must be in the flagged subset. The option is really "schg on the base, a
read-only mount for the updatable part". Root can lift the read-only mount
at securelevel 2, but while it is lifted nothing on it runs, and once it is
back read-only only listed hashes run. The weakness that remains is what
the list does not cover: interpreted input, listed binaries under other
names, and old signed releases (U5b).

Side note: the tests' own `LIST_OK` check calls signify on the symlink and
gets ELOOP (line 172); that is the test command, not the boot path, which
verifies (mode=enforce after every boot).
