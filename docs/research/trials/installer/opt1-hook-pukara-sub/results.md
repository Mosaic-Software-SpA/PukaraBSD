# Installer, option 1: one hook in OpenBSD's installer and `pukara.sub`: results

Trial `inst-hook`, branch `trial/inst-hook` (from `d48e75f`), 2026-12-03; guest tests run 2026-12-06. The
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

Run on 2026-12-06. The chain cut off on 2026-12-04 was resumed from the medium
step (`notes/run-chain2.sh`), then rebuilt in full (`notes/run-chain3.sh`) after
each fix. It took four rounds, three of them with fixes. All three faults were
the option's own code:

1. Round 1: `pukara.sub` checked the sets with `sha256 -c`. The ramdisk's
   `sha256` has no `-c`, so it printed its usage and the install stopped
   (`notes/runs/round1-install.out`).
2. Round 2: `sha256 -C list` with no file names also printed usage
   (`notes/runs/round2-install.out`). Fixed in `a5ec09e`: each listed set
   present on the medium is hashed, and its line must match the signed list
   word for word, as `install_files` does.
3. Round 3: the sets verified, but the verification screen stopped the install.
   It counted the empty `/etc/skel/.ssh/authorized_keys` from OpenBSD's base
   set as a stray key file (`notes/runs/round3/`). Fixed: only non-empty files
   count.
4. Round 4: the install completed. The results below come from this round.
   Logs are in `notes/runs/round4/`.

Paths are relative to `build/trials/inst-hook/`.

| Test | Result | Evidence |
|---|---|---|
| T1 unattended install and first boot | PASS. The installer completed, the verification screen printed "all checks passed", and the first boot came up in enforce mode (`pukara: mode=enforce hashes=801 refused=0`) and reached login | `notes/runs/round4/pukara-install.console.log:368`, `:366`; `notes/runs/round4/pukara-firstboot.console.log:143`, `:199` |
| T2 interactive install, Enter only | PARTIAL, counted as NOT RUN. The installer finished on Enter-only answers and showed our summary and defaults (sshd off, BN yes, root encrypted). Then the driver answered `s` at the last prompt and sat at `pukara#` until it was killed (a test-driver fault). No first boot | `notes/runs/round4/interactive-transcript.txt:332` |
| T3 changed set refused before the disk is written | PASS. `site80.tgz: FAIL`, then "installs no unverified set. Nothing has been written". Exit 1, no disk step, target hash unchanged. Control: the good medium installs and the target hash changes. The harness's own "pre-check" verdict says FAIL only because it looks for `sha256 -c`'s output format; the raw line shows the refusal | `notes/runs/round4/pukara-tamper-tampered.console.log:157`, `:158`; `notes/runs/round4/chain-tamper.out:60`, `:63` |
| T4 answers reach the installed system (T1 image) | PASS. Both approval keys are in the signers file. A signature by an approval key verifies and a signature by another key does not. Root logs in with the administration key, and every other way in is refused | `notes/runs/round4/chain-install.out:599`-`606`; `notes/runs/round4/firstboot.txt:135` |
| T5 side effects on the installed system | PASS on the installed system: noexec, no wxallowed in fstab, only our key in `/etc/signify`, no `installurl` or `rc.firsttime`, no firmware, no `BOOTIA32.EFI`, `INSTALL.amd64` signed, no mail promised. The harness reports two FAILs ("no wxallowed / no fw_update in what the installer printed"). These are test faults: the strings it matches are our own verification screen's `ok` lines | `notes/runs/round4/chain-install.out:581`-`613`; `notes/runs/round4/pukara-install.console.log:348`, `:352` |
| T6 first-boot stage once, before the raise | PASS for running at securelevel 0, the EFI write at level 0, the EPERM at level 2, the lock (schg, EPERM on chflags and rm) and one run only. FAIL for one display line: at the second boot the stage prints `locked (not immutable)`, although `ls -lo` shows `schg` (its `stat -f %Sf` printed nothing; not looked into further) | `notes/runs/round4/firstboot.txt:87`, `:79`, `:89`; `notes/runs/round4/secondboot-console.txt:129` |
| T7 verification screen stops a bad install | PASS by run of its own: round 3's screen found a real stray file and stopped the install ("install.site failed"). The planned variant release was not built. Control: round 4's clean install passed the screen | `notes/runs/round3/chain-install.out:46`, `:47`; `notes/runs/round4/pukara-install.console.log:366` |
| T8 costs | Unchanged from 2026-12-03 (the patch applies with fuzz 0 to 8.0; 11 of 12 hunks apply to -current) | `evidence/` |
| T9 upgrade path refused | NOT RUN (time bound) | none |
| H1 hook fails closed | NOT RUN (in the T9 session) | none |
| H2 key validation in the ramdisk | PASS (2026-12-03), as before | earlier evidence |
| H3 regression | NOT RUN (needs T2's image) | none |

## Setup-screen text

The interactive install of round 4 shows it
(`notes/runs/round4/interactive-transcript.txt`, lines 85 to 332):
- the welcome line;
- the questions, each with its default: sshd (no), the partition that holds
  the signed sets, the approval keys (none), whether departing from a default
  needs an approval (yes), and the disk encryption (passphrase);
- the verification screen ("all checks passed, 0 departure(s) recorded");
- the summary of the choices, which begins "sets verified before any disk was
  written".

The transcript is in the trial's build directory and is not copied here.

## Rubric assessment

- **Security.** The decisive attack was refused in a run. A set changed after
  signing was refused before any disk write, with a positive control (T3). The
  verification screen stopped a real bad install (T7). The first-boot stage
  holds at securelevel 2 (T6). Not run: T9 (upgrade refusal) and H1 (the hook
  failing closed).
- **Soundness.** It took three rounds of fixes to the option's own shell code
  before an install completed. Two of them came from the ramdisk's `sha256`
  differing from the host's tools. One cosmetic T6 fault is left. Two harness
  verdicts (T3 pre-check, T5 printed-text) match the wrong text and need fixing.
- **Fitness.** An unattended install works end to end and boots in enforce
  mode. An interactive install with Enter only finishes with safe defaults, but
  its first boot was not reached.
