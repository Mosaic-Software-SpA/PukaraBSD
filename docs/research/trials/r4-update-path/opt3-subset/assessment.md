# R4, option 3 (flags on a subset): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | By design the unflagged subset can be replaced by root (U3) and rolled back (U5b) |
| Ease of implementation | 3 | Small (160 image lines) but two rounds of fixes, and the U4 update step is blocked |
| Ease of maintenance | 3 | Own small code, but changes `rc.securelevel` and guards a release key |

Adjusted in review: ease of maintenance 2 to 3. Rules N1 and N2: `rc.securelevel` is the site's own file and the release key already exists, so neither counts against it. See `docs/research/option-ratings.md`, "How the ratings were made comparable".

## How secure the method is
- Rated 1 because the attacks that got through follow from the method: the subset is not flagged.
- Got through: root remounts `/usr/pukara` rw and replaces a script; `sh script` runs it as root and the change survives a reboot (U3).
- Got through: root points the site back at release 0 and the next boot enforces it (U5b).
- Held: direct exec of a replaced file is refused (U3); older bundle (U5a); wrong key and tampered bundle (U7).
- Held: the boot chain is flagged, so those writes were refused.
- Not run: power cut (U4 BLOCKED).
- Evidence: opt3-subset/results.md and r4-update-path/comparison.md on alpha.

## How easy it was to implement
- Size: openbsd-patch +0 -0; image +160 -4; tools +0 -0; build +106 -0; docs +753 (8 commits).
- Fault (option's): `rc.securelevel` handed signify a symlinked list, which it will not open (O_NOFOLLOW); A1 failed (cc18ecb).
- Fault (option's): `convert` copied only `bin` and `libexec` (cc18ecb).
- Fault (test's): `--tamper` could not overwrite a read-only bundle file (a08d6dd).
- Fault (test's): the tests' own `LIST_OK` check calls signify on the symlink.
- Still not working: `/sbin/pkr-site apply` refused in the guest at U4, cause unknown.
- One cycle: boot to login 53 s after an apply; no full cycle time noted.

## How easy it is to maintain
- Patch to OpenBSD's own files: none under `patches/`; 4 lines changed in the site `rc.securelevel`.
- Own code that ships: about 160 lines (`pkr-site` 143 lines).
- Per release: build and sign a site bundle; one reboot for new code to run.
- Per machine: a separate read-only `/usr/pukara` file system.
- Keys: the release signing key.
- Breaks without notice: signify's handling of links, `rc.securelevel` order; t3-tests catch it if run.
- Automated test: yes, t3-tests.py, not in a release step.
