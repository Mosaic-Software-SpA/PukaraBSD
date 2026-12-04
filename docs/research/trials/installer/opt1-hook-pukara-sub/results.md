# Installer, option 1: one hook in OpenBSD's installer and `pukara.sub`: results

Trial `inst-hook`, branch `trial/inst-hook` (from `d48e75f`), 2026-12-03. The
test plan is [test-plan.md](test-plan.md); the test IDs are the brief's.
Evidence paths are relative to `build/trials/inst-hook/` (git-ignored) unless
they start with `docs/` or `evidence/` (this directory).

The results by test are in the table under "Results by test" below.

## What was built

| Piece | File | Size |
|---|---|---|
| The hook and the in-place changes, a patch against OpenBSD 8.0 `distrib/miniroot`, applied with fuzz 0 | `patches/miniroot/0001-installer-hook-and-defaults.patch` | 12 hunks: 15 lines added (2 are comments, stripped in the ramdisk), 25 removed |
| PukaraBSD's part of the installer | `scripts/alpha/installer/pukara.sub` | 12 KB, 219 lines of code |
| The installer's notes, signed with the sets | `scripts/alpha/installer/INSTALL.amd64` | 105 lines |
| The ramdisk job: checks that the ramdisk holds exactly the release's `install.sub` and `.profile` through OpenBSD's own comment-stripping rule, applies the patch to those sources, puts the results back through the same rule, adds `pukara.sub`, parses all three with OpenBSD's ksh, runs the key-check table (H2) | `scripts/alpha/jobs/ramdisk.sh`, `make-ramdisk.sh` | |
| `INSTALL.amd64` in the release and its signed list | `scripts/alpha/make-release.py` | +8 lines |
| `install.site`: OpenBSD's keys removed; the answers set up (approval keys into the broker's allowed-signers file, administration keys into root's `authorized_keys` only with sshd on, `sshd_config` key-only); the record of the choices and departures; the records made immutable; the verification screen last, whose failure fails the install. Its own `noexec` rewrite of the fstab is gone: the installer writes it | `scripts/alpha/site/install.site` | |
| The verification screen | `scripts/alpha/site/usr/pukara/libexec/pukara-verify` | 200 lines |
| The first-boot setup, from `rc.securelevel` before the securelevel is raised | `scripts/alpha/site/usr/pukara/libexec/pukara-firstboot`, `site/etc/rc.securelevel` | |
| An EFI variable tool for the first-boot proof (base has none) | `prototype/kernel-tools/pukara-efivar.c`, `jobs/userland.sh` | 135 lines |
| The tests that need a guest | `scripts/alpha/make-image.py` (`install`, `interactive`, `check-tamper`, `check-verify-fail`, `check-upgrade`) | |

The hook itself is two lines in `install.sub`: `. /pukara.sub || exit 1` after
OpenBSD's definitions, and `pkr_questions` between `get_rootinfo` and
`encrypt_root`. The other hunks are the section 7.4 fixes and the two changed
defaults, which the audit asked to change in place.

## Results by test

The guest tests were never reached. A chain (`notes/run-chain.sh`: ramdisk,
release, medium, then install, interactive and check-tamper) was started at
about 19:35 UTC on 2026-12-04. Its ramdisk step (status 0, 71 s) and its
release step (status 0) finished. The medium step began at 19:37:13. Its log
(`build/logs/chain-medium.out`) stops after the builder line, with no status
line. No `chain-install.out`, `chain-interactive.out` or `chain-tamper.out`
exists. So the chain was cut off during the medium step, most likely by the
session restart at about 21:00. The logs show the cut-off but not its cause.

| Test | Result | Evidence |
|---|---|---|
| T1 unattended install and first boot | NOT RUN (the chain stopped before it) | none (`build/logs/chain-install.out` was never written) |
| T2 interactive install, Enter only | NOT RUN | none (`build/logs/chain-interactive.out` was never written) |
| T3 changed set refused before the disk is written | NOT RUN | none (`build/logs/chain-tamper.out` was never written) |
| T4 answers reach the installed system | NOT RUN (needs T1) | none |
| T5 side effects on the installed system | NOT RUN (needs T1) | none |
| T6 first-boot stage once, before the securelevel rises | NOT RUN (needs T1) | none |
| T7 verification screen stops a bad install | NOT RUN (no variant release was built) | none |
| T8 costs | PASS for the merge cost against -current: 11 of 12 hunks apply, and the wxallowed hunk fails loudly. NOT RUN for the ramdisk `df` (that is in the check-upgrade session) | `evidence/t8-merge.txt` |
| T9 upgrade path refused | NOT RUN (check-upgrade never ran) | none |
| H1 hook fails closed | NOT RUN (it is in the check-upgrade session) | none |
| H2 key validation in the ramdisk | PASS for the key table in the ramdisk's own ksh: every accept and refuse line is `ok`. This came after `b855825` fixed the `((` after `&&` parse that refused every key. NOT RUN for a bad key in an unattended response file | `build/logs/builder_clean-ramdisk.console.log` lines 208-221; `build/logs/chain-ramdisk.out` |
| H3 regression (`boot-test.sh` on the T2 image) | NOT RUN (needs T2) | none |

The release from this chain did build and sign: 7 sets including
`INSTALL.amd64` and `site80.tgz`, site set
`b447b3d0...f434f1` (`build/logs/chain-release.out`). The ramdisk is
`bsd.rd` `78971c4f...128e74`.

## Setup-screen text

No console log captured it. The setup questions (`pkr_questions`) appear
only in an install session, and no install session ran. The only
PukaraBSD text in a log is the patch itself, printed during the ramdisk job:
the welcome line, the refusal "PukaraBSD installs no unverified set." and the
closing "CONGRATULATIONS! Your PukaraBSD $MODE has been successfully
completed!". That is source code, not screen output
(`build/logs/builder_clean-ramdisk.console.log` lines 149-284).

## Rubric assessment (provisional: no guest test ran)

- **Security.** By design it fails closed. The hook is
  `. /pukara.sub || exit 1`, sets are checked with `signify -C` before any
  question writes the disk, and a failed checksum stops the install where
  OpenBSD used to ask. Only H2's key table has been shown to hold, in the
  ksh that matters. That test also caught a real bug that the host's mksh
  hid: every valid key was refused, which failed closed but was wrong.
  Without T3, H1 and T7, the fail-closed claims are untested.
- **Soundness.** The change is small and can be checked mechanically. The
  patch is 12 hunks, +15/-25, and applies with fuzz 0 to pristine 8.0. The
  ramdisk job checks that the ramdisk holds exactly the release's sources
  and parses the result with OpenBSD's ksh. The weak point is that
  `pukara.sub` replaces six whole functions. T8 shows that one of them,
  `prep_root_mail`, has already drifted from -current without any error,
  while the hunks fail loudly when they drift.
- **Fitness.** Nothing shows yet that it does the job. Whether an operator
  can install with the defaults (T2), whether the answers reach the system
  (T4) and whether the first boot behaves (T6) are all unknown. The next
  step is to run `notes/run-chain.sh` again from the medium step, then
  check-verify-fail and check-upgrade.
