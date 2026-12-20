# Installer, option 3 (setup program at first boot): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Runs at securelevel 0 and locks after (T6), stops on an unlocked program (T7); T3 and the 600-second gate not run |
| Ease of implementation | 3 | 592 lines in the image; two faults found by a dry run and fixed before installs |
| Ease of maintenance | 2 | Depends on the order of steps in `/etc/rc`, unguarded; plus the alpha's four `install.sub` lines |

Adjusted in review: ease of maintenance 1 to 2. Rule N4: it depends on the order of steps in `/etc/rc`, which the trial's T6 and T7 would catch if it changed; that weighs like a patch to `/etc/rc`, not more. See `docs/research/option-ratings.md`, "How the ratings were made comparable".

## How secure the method is
- T6 PASS: setup ran at securelevel 0; afterwards securelevel 2 and the same write refused (results.md, T6).
- T7 PASS: removing `schg` from one program stopped the boot (positive control in single user).
- T2 PASS: Enter on an unencrypted disk halts the boot, the safe default.
- T4/T5 PASS (partial): `PasswordAuthentication no`, `PermitRootLogin prohibit-password`.
- T3 NOT RUN: no refusal line in the logs; same installer as option 2, whose T3 failed.
- 600-second unattended gate: NOT RUN.
- T9 BLOCKED: the harness did not attach the release medium.
- Weakness: an unencrypted install can be fixed only by reinstalling.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +592 -0, tools +0 -0, build +33 -2, docs +1301.
- `pukara-setup` 450 lines, `efivar.pl` 73 (test hook), `install.site` +64, `rc.securelevel` +5.
- Fault: ksh's built-in alias `stop` broke a function name (the option's; fixed in 39f8aab).
- Fault: a key check read its argument after `set --` (the option's; fixed in 39f8aab).
- Driver fixes for T6, T7 and T9 (the test's; 4c2a550).
- Still does not work: T3 has no verdict, T9 is blocked.

## How easy it is to maintain
- Patch to OpenBSD's own files: none beyond the alpha's four lines of `install.sub`.
- Own code that ships: about 590 lines (`pukara-setup`, `install.site`, `rc.securelevel`).
- Depends on `/etc/rc` order: host keys (571), `rc.securelevel` (636), securelevel (639), `sshd` (672).
- That order is unchanged in OpenBSD current today, but nothing guards it.
- Rating 1 because the method rests on `/etc/rc` step order, which may change without notice.
- A boot test with T6 and T7 would catch a change, if run at each release.
- Keys or secrets added: test keys only.
- Automated test: the trial's drivers for T2, T6, T7, run by hand.
