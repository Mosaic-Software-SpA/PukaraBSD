# Trial r11-purpose-release: results

Run on 2026-12-06 on the host, no guest. The plan's design: one signify key per
purpose and release (`pukara-test-NN-vexec` signs only the load-time list,
`pukara-test-NN-base` signs only the sets' `SHA256`). Implemented in
`scripts/alpha/make-test-keys.sh` (makes the keys, `PUKARA_KEY_RELEASE`, default 00),
`scripts/alpha/make-release.py` (list signed with the vexec key, installed as
`/etc/signify/pukara-vexec.pub`; sets signed with the base key),
`scripts/alpha/site/etc/rc.securelevel` (checks the list with `pukara-vexec.pub`),
`make-image.py` and `make-ramdisk.sh` (the installer's key is the base key).

Test: `docs/research/trials/r11-security/purpose-release/run-pr-tests.sh`, which runs the verifiers' own commands
(rc.securelevel: `signify -V -q -p KEY -x LIST.sig -m LIST`; installer:
`signify -C -p KEY -x SHA256.sig`) on the trial's release list (919 lines) and sets.
Log: `build/trials/r11-purpose-release/build/logs/r11-purpose-pr-20261206T192147Z.log`.

| Test | Baseline (one key) | New (key per purpose and release) | Result | Log line |
|---|---|---|---|---|
| PR-0 good list, good sets | accepted, accepted | accepted, accepted | PASS | 2-3, 7-8 |
| PR-1 SHA256.sig as the list | **accepted** | refused (wrong key) | PASS | 4, 9 |
| PR-2 list as SHA256.sig | signature verified, then fails on missing files | refused (wrong key) | PASS | 5, 12, 10 |
| PR-3 list of another release (01) | a list signed with the one key is accepted | refused (wrong key) | PASS | 6, 11 |
| PR-0 boot to `enforce` with the new list | | | NOT RUN (no image rebuilt) | |
| Full installer run with swapped SHA256.sig | | | NOT RUN | |

Baseline answer: yes, today's list check accepts the sets' manifest as a list (line 4).

Not tested / left out:
- `make-release.py` was not run end to end and no image was built or booted: the
  host test re-signs the trial's list and `SHA256` the same way the edited code does.
- The brief's variant "a file with no purpose line" does not apply: this design has
  no purpose line (the plan rejected it because `pukara-kctl` and `signify -C` refuse
  unknown lines). The key is the purpose and the release.
- The keys are not made immutable; root at securelevel 2 could replace
  `/etc/signify/pukara-vexec.pub` (trial r11-fail-closed).
- No rotation tooling beyond `PUKARA_KEY_RELEASE`.

## Rubric
- **Security:** cross-use and replay across releases refused in every decisive case, with positive controls.
- **Soundness:** no new parser; signify's key is the domain separation, as OpenBSD does.
- **Fitness:** about 30 lines of build scripts; two keys per release to keep.

**Recommendation:** adopt; boot test with a rebuilt image before the release.
