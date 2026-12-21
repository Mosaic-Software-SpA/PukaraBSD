# Installer, option 2 (the alpha's installer as it is): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 2 | A tampered set wrote the disk before refusal; Enter gives an unencrypted disk with `sshd` on; fixes are implementation changes |
| Ease of implementation | 5 | Nothing new: the alpha's four lines of `install.sub`; the unattended path worked, the interactive and upgrade paths do not |
| Ease of maintenance | 2 | A four-line patch to the installer, which changes often; it applies to current OpenBSD today |

Adjusted in review: ease of implementation 3 to 5. Rule N3: this option leaves the alpha as it is, so there is nothing to implement; what does not work counts under security. See `docs/research/option-ratings.md`, "How the ratings were made comparable".

## How secure the method is
- T1 PASS: every set verified, encrypted, `sshd` NO, `noexec` (results.md, T1).
- T3 FAIL: the tampered set was refused, but only after the disk was partitioned, encrypted, formatted and mounted.
- T2 FAIL: Enter gives no site set, no encryption, `sshd` on; the disk then does not boot under Secure Boot.
- T4 FAIL: no question for approval keys; `sshd` configuration allows passwords.
- T5 FAIL: `wxallowed` on `/usr/local`, 36 OpenBSD keys, `installurl` to OpenBSD's mirror.
- T6 FAIL: no setup stage before the securelevel rises.
- T7 FAIL: a listed file without its flag boots to `login:` without a word; vexec still refuses it at run time.
- T9 FAIL: the upgrade is not refused and leaves a half-upgraded disk.
- Evidence: `build/work/` logs named in results.md for each test.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +0 -0, tools +0 -0, build +0 -0, docs +1038.
- Nothing written for the option: it is the baseline.
- Faults on the way: three T9 driver corrections and a `fetch-release.sh` symlink fault (the test's).
- T9 step C timed out after 4.5 hours (the test's driver).
- Still does not work: the interactive install, the tampered-set order, the upgrade path.

## How easy it is to maintain
- Patch to OpenBSD's own files: four lines of `install.sub` (T8).
- They applied to OpenBSD current, four of four lines (T8).
- Own code that ships: site set text 392 lines, already the alpha's.
- Repeated work: refit the `install.sub` lines at each release.
- Keys or secrets added: none.
- Breaks without notice: an `install.sub` change; the image build would show it.
- Automated test: the trial's drivers under `tests/`, run by hand.
