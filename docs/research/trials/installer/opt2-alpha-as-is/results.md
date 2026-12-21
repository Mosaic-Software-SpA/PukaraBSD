# Results: installer option 2, the alpha's installer as it is (baseline)

Trial `inst-asis`, branch `trial/inst-asis`. Test plan: commit `366eeac`. Drivers: `tests/` (commits `b323324` and the one that adds this file). No change to the installer, the sets or the image: this is the baseline. Evidence paths are relative to `build/trials/inst-asis/` (git-ignored, kept on the machine); run stamps are the dates in the logs (2026-12-03, UTC).

## Summary

| Test | Result | In one line |
|---|---|---|
| T1 unattended install | PASS | every set verified; first boot to `login:`; encrypted; `sshd` NO; `noexec` |
| T2 interactive, Enter only | FAIL | four answers forced; Enter gives no site set, no encryption, `sshd` on; the result does not boot under Secure Boot |
| T3 tampered set | FAIL | refused and nothing unpacked, but only after the disk was partitioned, encrypted, formatted and mounted |
| T4 answers reach the system | FAIL | no question for approval keys or BN; nothing stored; `sshd` off, but its configuration allows passwords |
| T5 side effects | FAIL | `wxallowed`, 36 OpenBSD keys, `installurl` to cdn.openbsd.org, `BOOTIA32.EFI`, "OpenBSD" closing message; `noexec` and no `rc.firsttime` are fine |
| T6 setup stage before the securelevel rises | FAIL | there is no stage; `rc.firsttime` runs at securelevel 2, where the level-0 action is refused |
| T7 verification screen | FAIL | a listed file without its flag: the boot reaches `login:` without a word |
| T8 costs | measured | four lines of `install.sub`; no ramdisk space; merges into current OpenBSD |
| T9 upgrade path | FAIL | not refused: after an unlock by hand it verifies, replaces the kernels, fails on 784 immutable files (836 refusals) and leaves a half-upgraded disk |

## Per test

### T1 PASS
- `build/work/t1-medium-install.log` (ends `exit 0`), `build/work/image/install-transcript.txt`, `build/work/image/firstboot.txt`. Every set: "Verifying ..." then "Signature Verified". Install 150 s; first boot: passphrase prompt, `login:` after 55 s; `sshd` flags `NO`; `/` on a softraid CRYPTO volume; `/tmp`, `/home`, `/var` `noexec` (added by `install.site`; the installer wrote `nodev,nosuid` only).
- Response-file lines that exist only to work around the installer: `INSTALL.amd64 not found ... = yes`, `Set name(s) = +site*`, the GPT question twice, `Which speed should com0 use = 115200` (default 9600), `Location of sets = disk` (default `cd0`, an empty drive).

### T2 FAIL
- `build/work/t2/t2-opt2/install.txt`, `answers.md`, `result.txt`, `firstboot-console-before-stop.log`; driver log `build/work/t2-opt2.log`.
- Forced answers (each refused Enter first): host name ("A response is required."), root password twice ("The root password must be set."), `Location of sets? (cd0 disk or 'done') [cd0]` (Enter asks again) → `disk`, `INSTALL.amd64 not found. Use sets found here anyway? [no]` (Enter goes back to the set location) → `yes`. The time zone had a default (`[Canada/Mountain]`): the prediction was wrong there. 31 Enter answers.
- Taken by Enter: `Start sshd(8) by default? [yes]`, `Encrypt the root disk with a (p)assphrase or (k)eydisk? [no]`, and the set list `[ ] site80.tgz` (not selected). No PukaraBSD question; the installer says OpenBSD throughout: "CONGRATULATIONS! Your OpenBSD install has been successfully completed!".
- Not predicted: the installed disk does not boot. `BdsDxe: failed to load Boot0002 "OpenBSD" from HD(1,GPT,...)/\EFI\OPENBSD\BOOTX64.EFI: Access Denied` ... `BdsDxe: No bootable option or device was found.` Our signed loader is carried by the site set; without it `installboot` copied the base set's unsigned loader, which Secure Boot (our keys only) refuses. The first-boot guest was stopped by hand at 05:52:43 after 12 minutes at that screen.

### T3 FAIL (the audit's claim is confirmed)
- `build/work/t3/t3-opt2/result.txt`, `installer.txt`; log `build/work/t3-opt2.log`.
- h0 (before boot) `5db3bc7f...42ab` = h1 (at the ramdisk shell, positive control) ; h2 (after the refusal) `cc7841d5...510d`. 18,350,080 bytes written: protective MBR (type 0xee), GPT header "EFI PART", EFI Sys and OpenBSD partitions, `a: RAID`, "Configuring the crypto chunk sd0...", `sd3 ... <OPENBSD, SR CRYPTO, 006>`, nine `newfs` and mounts on `/mnt`, all before the first "Verifying  SHA256.sig".
- The refusal itself works: "Checksum test for site80.tgz failed. PukaraBSD installs no unverified set.", installer exit 1, no "Installing" line, `/mnt` holds only `home tmp usr var` (mount points). The other control (T1: the untampered medium installs) holds.

### T4 FAIL
- `build/work/t45-opt2.log` (session log `build/logs/session-t45-opt2-20261203T054649Z.out`).
- No `/etc/pukara/approval`, no `/etc/pukara/setup`: nothing asks for approval keys or the BN choice. `sshd` flags `NO`, no `sshd` process, nothing listens. But `sshd -T`: `PasswordAuthentication yes`, `KbdInteractiveAuthentication yes`, `AuthorizedKeysFile .ssh/authorized_keys`, non-FIDO key types accepted: whoever enables `sshd` gets password logins, not plan 13's. `/var/log/install.resp.29400` (mode 600) keeps the installer's answers, no secrets. No summary beyond "CONGRATULATIONS!".

### T5 FAIL
- Same log. `/etc/fstab`: `noexec` on `/home`, `/tmp`, `/var` (PASS); `/usr/local` `rw,wxallowed,nodev`, mounted `wxallowed` (FAIL, R11). `/etc/rc.firsttime` absent (`install.site` deletes it: no `fw_update`, no `syspatch -c` at first boot). Root's mail: only "Welcome to OpenBSD 8.0!", although the closing message promises mail. `/etc/installurl`: `https://cdn.openbsd.org/pub/OpenBSD`. `/etc/signify`: 36 OpenBSD keys (7.3 to 8.1: base, fw, pkg, syspatch) beside ours. EFI system partition `sd0i`: `/efi/BOOT/BOOTIA32.EFI` (134656 bytes, `27a02946...`, OpenBSD's, unsigned) beside our `BOOTX64.EFI` (`9a5e64be...`) in `efi/BOOT` and `efi/openbsd`.
- What the tools would contact (no network here): `sysupgrade -n` "Fetching from https://cdn.openbsd.org/pub/OpenBSD/8.1/amd64/" then 8.0; `syspatch -c` cdn.openbsd.org; `fw_update -n -v` "Cannot fetch http://firmware.openbsd.org/firmware/8.0/SHA256.sig". During the install the installer ran `fw_update` ("fw_update: add none; update none"), before anything of ours runs.

### T6 FAIL (no setup stage exists)
- `build/work/t67-single-opt2.log`, `build/work/t67-normal-opt2.log`.
- Positive control, single-user (securelevel 0): "efivar: set PukaraTrialT6: ok", read back "single-user (11 bytes, attributes 0x7)"; on the host the name occurs once in that session's variable store (`build/work/boot-test/20261203T054746Z/t67-single-opt2-s-vars.fd`).
- A first-boot program run from `rc.firsttime` (the probe planted there): "probe: kern.securelevel=2", "vexec: mode=enforce", nothing listening, and "efivar: set PukaraTrialT6: error EPERM (Operation not permitted)". `/etc/rc` runs `rc.firsttime` after raising the securelevel; whatever needs level 0 cannot be done there.

### T7 FAIL
- `build/work/t67-normal-opt2.log`. `/usr/bin/banner` unflagged in single-user mode; the next normal boot reached `login:` and printed nothing about it. Positive control `check-immutable.sh`: "not immutable: /usr/bin/banner", exit 1. At run time vexec refuses the file: "vexec: refused exec of /usr/bin/banner by sh[69694] uid 0: not immutable". The guard exists; the boot does not stop or say so.

### T8 costs
- OpenBSD files changed: `install.sub`, four lines (`build/work/ramdisk-out/install.sub.diff` of the shared build, eight diff lines). Ramdisk 3535 KB, 295 KB free before and after the change (`build/work/ramdisk-out/ramdisk-df.txt`; the trial's `bsd.rd` is that one, SHA-256 `ea78af06...`).
- Our files: site set text 392 lines (`install.site` 157), `jobs/ramdisk.sh` 172, `make-image.py` 1003 (image building, not shipped); `site80.tgz` 2,713,828 bytes.
- Release merge: the alpha's whole-line edit applied to `install.sub` of OpenBSD current (`openbsd-src` at `5da2b32c6c8`; the file last changed in `4f744d714b5`, 2026-11-19, six lines different from 8.0 ignoring indentation): four of four lines matched.

### T9 FAIL
- Step A (`build/work/t9/t9-opt2/`): `(U)pgrade`, then "Available disks are: none." and "Which disk is the root disk? ('?' for details)" with no default; Enter loops. Nothing says that PukaraBSD does not support upgrades.
- Step B (`build/work/t9/t9-opt2-d/upgrade.txt`, `answers.md`), what a person who knows the system can do: `!(cd /dev && sh MAKEDEV sd0) && bioctl -c C -l /dev/sd0a softraid0` and the passphrase ("CRYPTO volume attached as sd2"); type `sd2` (still no default); `no` at "Is the disk partition already mounted? [yes]". Then the sets are verified with our key and "Installing bsd", "bsd.mp", "bsd.rd" replace the kernels (not immutable); `base80.tgz` gives 884 tar errors such as "tar: Could not unlink ./usr/lib/libc.so.104.0: Operation not permitted" (the immutable files) and "Installation of base80.tgz failed. Continue anyway? [no]". Left: a disk with replaced kernels and a partly replaced base.
- Step C (answer `yes` there, `build/work/t9/t9-opt2-e/`, console `build/logs/t9-opt2-e-upgrade.console.log`): TIMEOUT. The driver did not answer the next "Location of sets? (cd0 disk or 'done') [disk]"; the coordinator stopped the guest after 4.5 hours. The end state after a forced upgrade is not known.

## Deviations from the plan
- T2: the time-zone prediction was wrong (it has a default); the unbootable result was not predicted; the first-boot guest was stopped by hand.
- T6: the read-back of the variable in the later normal boot gave ENOENT because `pkrsession` gives every session a fresh copy of the UEFI variables; the host check of the single-user session's copy is the evidence.
- T9 needed three driver corrections (device nodes for `bioctl`, typing `sd2`, `no` at the mount question); each is what the person would have to type, and each is recorded. Step C timed out.
- Harness: `fetch-release.sh` deleted the trial's symlinked `8.0-amd64-SHA256.sig` (signify refuses to open a symlink); fixed in the trial by copying both upstream `SHA256.sig` files.

## Assessment by the rubric
- **Security: fails.** What holds: no unverified set is installed (T1, T3) and vexec refuses an unflagged file at run time (T7). What does not: the target disk is written before verification (T3); Enter gives an unencrypted disk with `sshd` on (T2); OpenBSD's keys, `installurl` and `wxallowed` stay (T5); the upgrade path is open and leaves a half-upgraded system (T9); a failed check does not stop the boot (T7); `sshd` would accept passwords if enabled (T4).
- **Soundness: fails on its failure paths.** The unattended path works (T1). The interactive path ends in a machine that does not boot (T2), the tampered-set refusal comes after the disk is changed (T3), the upgrade half-applies (T9).
- **Fitness: cheapest to carry, worst to use.** Four lines of `install.sub` that still apply to current OpenBSD and no ramdisk space (T8); but a person at the console cannot install PukaraBSD by accepting the defaults, and an unattended install needs five answers that only work around the installer.
- **Verdict:** the baseline does not meet the yardstick on any of points 1, 3, 5, 6, 7 (the list in the test plan).
