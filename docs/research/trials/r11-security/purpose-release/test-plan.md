# Trial r11-purpose-release: test plan

Written on 2026-12-03, before the implementation, on branch `trial/r11-purpose-release` made from the alpha commit `d48e75f`.

## The item, in the audit's words
Third audit, section 5, R11: "separate signed objects by purpose and release, so a list cannot pass as a manifest". The alpha signs two objects with one key (`pukara-test-release`): the list for load-time verification (`/etc/pukara/vexec.manifest`, detached signature) and the sets' `SHA256` (embedded signature, `SHA256.sig`, checked by the installer). Both are lines `SHA256 (NAME) = HEX`. A signify signature covers only the bytes, so the message of `SHA256.sig` with its signature lines verifies as a list, and a list joined to its signature verifies as `SHA256.sig`. Nothing names the release either: any list ever signed with the key verifies on any system that trusts it.

## What it must achieve
1. The list check refuses the release's set manifest, and the installer's set check refuses a list.
2. A list of another release is refused.
3. The good list and the good sets still pass. No kernel change.

## Design to be tested
One signing key per purpose and release, as OpenBSD does (`openbsd-80-base.pub`, `openbsd-80-pkg.pub`, `openbsd-80-syspatch.pub`): `pukara-test-00-vexec` signs only lists, `pukara-test-00-base` signs only the sets' `SHA256`. `/etc/rc.securelevel` checks the list with the `vexec` key; the installer (`PUB_KEY` in the ramdisk's `install.sub`, set by `jobs/ramdisk.sh`) checks the sets with the `base` key. A later release gets new keys (`-01-`). The public keys are created with the test keys (`make-test-keys` step, trial build only) and installed in `/etc/signify/`.

Alternatives considered:
| Option | For | Against |
|---|---|---|
| **a key per purpose and release (chosen)** | no new format or parser; signify's domain separation is the key; OpenBSD's practice; the trust anchor is the installed key itself | more keys to keep; the release is a key, not a field |
| a signed statement (`purpose:`, `release:`, `SHA256 (object) = HEX`), one key | one key; the release is spelled out | new parsing code in `rc.securelevel` and in the ramdisk's shell; the release to compare with must come from a file root cannot change |
| a purpose line inside the list | one file | `pukara-kctl` and `signify -C` refuse lines they do not know; both would change |

Limit: the keys must be immutable for this to hold against root at securelevel 2 (trial r11-fail-closed flags them); this trial does not flag them.

## Environment
- Baseline: the alpha image and release.
- New, list side: the alpha image changed in single-user mode exactly as the new release would install it: the `vexec` public key in `/etc/signify/`, the new `rc.securelevel`, the list re-signed with the `vexec` key (faithful for the boot-time check: these files are not listed or flagged). New, set side: the release built on the host with the two keys, and the installer's own command (`signify -C -p KEY -x SHA256.sig`, as `install.sub` runs it) run in the guest on the release's sets. A full installer run with a swapped `SHA256.sig` is NOT RUN unless time allows.

## Test cases (baseline and new)
- **PR-0 (positive control).** The good list boots to `enforce`; the good `SHA256.sig` checks the sets.
- **PR-1 (manifest as list).** The message of `SHA256.sig` as `vexec.manifest`, its two signature lines as `vexec.manifest.sig`: baseline: verifies, and the boot hands the kernel the sets' hashes; new: refused, nothing loaded.
- **PR-2 (list as manifest).** The list's signature lines and the list joined as `SHA256.sig`, checked by the installer's command: baseline: the signature verifies (the check then fails only because no set is named); new: the signature is refused.
- **PR-3 (another release).** A list signed with the next release's key (`pukara-test-01-vexec`): new: refused. Baseline: a list signed with the one key verifies whatever it lists.

## What this trial cannot test
- The full installer run with a swapped `SHA256.sig` (see Environment).
- The boot loader's own checks (another trial).
