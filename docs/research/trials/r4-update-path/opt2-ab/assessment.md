# R4, option 2 (two system partitions): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Root wrote the inactive system but early boot refused to switch to it; several decisive variants not run |
| Ease of implementation | 2 | 436 image and 273 build lines; a power cut during staging still needs a manual fsck |
| Ease of maintenance | 3 | Second 10.2 GB system and partitions on every machine, early-boot hook in `rc.securelevel`, a release key |

Adjusted in review: ease of maintenance 2 to 3. Rules N1 and N2, as for option 3: `rc.securelevel` is the site's own file and the release key already exists, so neither counts against it. What is left is medium-sized own code and a second system on each machine, which the installer lays out. See `docs/research/option-ratings.md`, "How the ratings were made comparable".

## How secure the method is
- Held: root mounted the inactive system, replaced `/bsd` and a script, set `schg`; the early-boot check refused the switch, and a genuine update worked after (U3a 1).
- Held: downgrade and hand-made request for an older release (U5); wrong key and tampered file (U7).
- Held: a release that fails its first boot switches back by itself (A2).
- Not run: the hand-written request (U3a 2), U3b, U3c; the label write named the wrong disk (U3a 3).
- Gap shared by all options: `vexec.mode=off` written at securelevel 2 persists (T0).
- A tampered file is accepted at stage and refused only in early boot.
- Evidence: opt2-ab/results.md and r4-update-path/comparison.md on alpha.

## How easy it was to implement
- Size: openbsd-patch +0 -0; image +436 -0; tools +0 -0; build +273 -0; docs +1095 (8 commits).
- Fault (test's): fdisk field bug in the X1 driver hung the first run.
- Fault (test's): `tar_to_disk` stored uid/gid 0, so genuine bundles were refused.
- Fault (test's): console lines end in `\r\r\n` and c4/c5 named the wrong disk, so no U4 cut fired.
- Fault (option's): robustness fixes in pkr-ab (6950f35); the `/usr` spec had to ignore KARL's work area (464d140).
- Fault (option's): a cut during staging leaves the inactive `/usr` failing `fsck -p`; later updates refused (U4).
- Still not working: U4 recovery; U4 cuts c2 to c5 blocked.
- One cycle: the check-and-switch boot takes 141 to 149 s; staging 78 to 96 s.

## How easy it is to maintain
- Patch to OpenBSD's own files: none under `patches/`; adds 9 lines to the site `rc.securelevel`.
- Own code that ships: about 436 lines (`pkr-ab` 388 lines).
- Per release: build and sign a bundle with specs; two reboots per update.
- Per machine: a second system partition set (10.2 GB) and labels; an fsck by hand after a cut in staging.
- Keys: the release signing key.
- Breaks without notice: early-boot order around `rc.securelevel` and disk naming; abdrive tests catch it if run.
- Automated test: yes, abdrive.py and t-u4.py, not in a release step.
