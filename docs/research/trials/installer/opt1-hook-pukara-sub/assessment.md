# Installer, option 1 (one hook in OpenBSD's installer, `pukara.sub`): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | A changed set was refused before any disk write (with a control), and the screen stopped a bad install; T9 and H1 were not run |
| Ease of implementation | 2 | A large change (about 2,000 lines with tests), including an installer patch; three rounds of fixes before the first install completed; one display fault left |
| Ease of maintenance | 2 | A 12-hunk patch to `install.sub` and `dot.profile`, plus six whole functions replaced in `pukara.sub`, to fit again at every release |

## How secure the method is
- Tampered set: `site80.tgz: FAIL`, the install was refused, and the target hash was unchanged. Control: the good medium changed the target (results.md, T3; `notes/runs/round4/pukara-tamper-tampered.console.log`, `chain-tamper.out`).
- Unattended install: it completed, and the first boot came up in enforce mode (`mode=enforce hashes=801 refused=0`) and reached login (T1; `notes/runs/round4/pukara-firstboot.console.log`).
- The verification screen stopped a real bad install in round 3 (T7; `notes/runs/round3/chain-install.out`).
- At securelevel 2 the EFI write and changes to the lock file were refused with EPERM, after the same actions worked at level 0 (T6; `notes/runs/round4/firstboot.txt`).
- Administration: only key login works; a signature by a key that is not an approval key is refused (T4).
- Not run: T9 (upgrade refusal), H1 (the hook failing closed), T2's first boot.

## How easy it was to implement
- Size (trial-metrics): openbsd-patch +167; image +379 -53; tools +135; build +1301 -109; docs +404. 13 commits before this run.
- Fault 1 (option): the set check used `sha256 -c`, which the ramdisk's `sha256` lacks.
- Fault 2 (option): `sha256 -C` without file names prints usage. Replaced by a line-by-line comparison like `install_files`.
- Fault 3 (option): the verification screen treated base's empty `/etc/skel/.ssh/authorized_keys` as a stray key.
- Fault 4 (option, left): the second boot prints `locked (not immutable)` although the marker has schg.
- Fault 5 (test): the earlier chain was cut off by a session restart, which left a stale builder layer.
- Faults 6 and 7 (test): the T3 pre-check and T5 printed-text verdicts match the wrong text.
- Fault 8 (test): the T2 driver answers `s` at the last prompt and hangs.
- Faults 1 to 3 all show up only in a full rebuild. Each round is ramdisk, release, medium, install: about 6 minutes to the set check, about 15 minutes to the second boot.

## How easy it is to maintain
- Patch to OpenBSD's own files: 12 hunks (+15 -25) in `distrib/miniroot/install.sub` and `dot.profile`. They apply with fuzz 0 to 8.0; one hunk fails loudly against -current (T8).
- Own code that ships: `pukara.sub` (219 lines), install.site changes, `pukara-verify`, `pukara-firstboot`, `pukara-efivar` (135 lines of C).
- Each release: fit the patch again, and recheck the six replaced functions by hand. `prep_root_mail` has already drifted in -current with no error.
- Keys: none new (the release key already exists).
- Breaks without notice: changes in the ramdisk's tools (as `sha256` showed) or in the bodies of the replaced functions. The install test catches the first kind, not always the second.
- Automated test: yes. `make-image.py install` and `check-tamper` (once their two verdicts are fixed).
