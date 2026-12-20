# R11, bsd-flags: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Every decisive root attack at securelevel 2 refused against a positive control; BF-8b, BF-9 not run. |
| Ease of implementation | 4 | About 120 shipped and build lines; worked on its first boot; faults were the test's. |
| Ease of maintenance | 2 | Own files, plus one anchored edit of /etc/rc that make-release checks; clashes with real relinking. |

Adjusted in review: ease of maintenance 3 to 2. Rule N4: the release step edits OpenBSD's `/etc/rc` at an anchor; the scale puts a change to `/etc/rc` at 2, as for R4 option 1. See `docs/research/option-ratings.md`, "How the ratings were made comparable".

## How secure the method is
- BF-2: ten ways to change or replace /bsd as root at securelevel 2 refused; hash, inode and mode unchanged (build/trials/r11-bsd-flags/build/logs/r11-new-flags-20261206T200159Z.txt lines 37-57).
- BF-4: boot.conf append refused; next boot runs /bsd (lines 62, 87).
- BF-5: /bsd.upgrade cannot be planted; loader says "not u+x" (lines 64-69, 87).
- Positive control: the baseline lets all three through (build/trials/r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt lines 89-153).
- BF-3: at securelevel 0 the change is possible, so the flags are what refuse BF-2.
- Not run: BF-8b (real crash dump), BF-9 (boot-test), BF-7 grep.
- Not covered by design: the boot> prompt and the disk while off.

## How easy it was to implement
- Size (trial-metrics): image +76 -6, build +44 -2, openbsd-patch 0, tools 0, docs +91.
- Fault: trial upstream/ lacked the arch SHA256.sig; signify refuses a symlink. Harness, not option.
- Fault: mv prompts "override?" on a tty and hung the first run. Test, not option.
- No fault in the option's own code: it booted clean on the first build.
- Still not working: a real relink kit cannot replace a flagged /bsd (by design).
- One cycle: full image build about 7 min, test run about 6 min.

## How easy it is to maintain
- Patch to OpenBSD's files: none under patches/; make-release.py derives /etc/rc with one anchored edit (chmod og-rwx /bsd) and dies if the anchor moves.
- Own code that ships: about 76 lines (install.site, boot.files, check-immutable.sh).
- Per release: none by hand; the release lists the kernels automatically.
- Per machine: changing boot.conf or a kernel needs a single-user boot.
- Keys or secrets: none.
- Breaks without notice: a new file the loader reads to pick a kernel (as /bsd.upgrade was); rc changes are caught by the anchor check.
- Automated test: check-immutable.sh at boot; the r11-run new-flags script is a working tool, not in boot-test.
