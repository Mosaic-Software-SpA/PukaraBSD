# Test plan: installer option 3, OpenBSD's installer kept as the alpha has it, PukaraBSD's questions in a setup program at first boot

Trial `inst-firstboot`, branch `trial/inst-firstboot`, made from `d48e75f`. Written before the implementation; the results go in `results.md` beside it. The common suite (T1 to T9) is the one both installer trials use; option 2 (`trial/inst-asis`, `docs/research/trials/installer/opt2-alpha-as-is/`) is the baseline, run with the same drivers.

## The option

Decision AP, read in its strictest form: OpenBSD's installer stays exactly as the alpha has it (four lines of `install.sub` changed: our release key twice, and the two questions that could install an unverified set now refuse). Every question and default that PukaraBSD adds moves to a setup program that runs once, at the first boot, from `/etc/rc.securelevel`, before that script raises the securelevel:

- on the console, with an explanation for each question and a safe default for each;
- unattended, from an answer file, when one is present (plan 13: "a headless image enables key-only administration from provisioning data");
- locked afterwards by an immutable marker (`chflags schg`), so that it cannot run again from a running system.

Whatever the installer gets wrong and `install.site` can undo, `install.site` undoes. The questions:

1. Approval keys: up to two FIDO2 public keys (decision AJ: two tokens per person), stored for the approval broker. Software keys are accepted for now (third audit, R10 option 1: interim software approval keys, recorded under BN with an end date).
2. Administration over SSH: the public keys of the administrators (decision AG: `sshd` off until setup enables it; plan 13: key-only, FIDO keys only, a PIN and a touch for every use). No key, no `sshd`.
3. Whether departing from a default needs an approval (decision BN; plan 01's explanation, quoted on the screen, including "What it gives up").

The brief names the `sshd` default "decision Y"; Y is the ISC licence. The decisions that apply are AG and plan 13, and this plan uses those.

## What a sound installer must achieve (the yardstick, the same for every option)

1. A person at the console who presses Enter at every question gets a secure system: encrypted, `sshd` off, the PukaraBSD questions asked with explanations.
2. An unattended install needs no answer that exists only to work around the installer.
3. Nothing unverified is installed, and the target disk is not written before the sets are verified.
4. Every answer reaches the installed system, and the person sees a summary.
5. The installed system has none of the side effects of section 7.4 of the third audit (`wxallowed`, OpenBSD's keys, `installurl`, contacts to openbsd.org, `BOOTIA32.EFI`, a closing message that promises what does not happen).
6. The setup runs exactly once, before the securelevel rises, and is locked afterwards.
7. A failed check stops the install or the first boot with a clear message.
8. It costs little to carry across OpenBSD releases.

## The design to be implemented (so that the tests have something definite to test)

No change to `install.sub` beyond the alpha's four lines; no change to the ramdisk or the medium. Everything is in the site set, plus a harness option in `make-image.py`.

- **`/usr/pukara/libexec/pukara-setup`** (sh). Called by `/etc/rc.securelevel` after load-time verification is set up and before `sysctl kern.securelevel=2`.
  - If `/etc/pukara/setup/done` exists: prints one line ("setup was done on ...; it is locked") and returns.
  - First, a verification screen: the alpha's `check-immutable.sh` (every file in the verification list present and `schg`), the root file system on a softraid CRYPTO volume, and the state left by `install.site` (no `wxallowed`, `noexec` on `/tmp`, `/home`, `/var`, no OpenBSD key in `/etc/signify`). A failed file check stops the boot (`halt`) with the failure on the screen and in `/var/log/pukara-setup.log`; the setup is not locked and runs again at the next boot.
  - An unencrypted root (OpenBSD's installer defaults to no encryption, and option 3 cannot change that default nor encrypt afterwards) is a departure from decision AF: on the console the default is to stop (`halt`) so that the person can reinstall; typing `accept` goes on and records the departure. Unattended, the same unless the answer file says `unencrypted root = accept`.
  - Answer file: `/etc/pukara/setup.conf` if present, else a disk (not the root disk or its chunks) whose raw contents are a tar archive holding `pukara-setup.conf` (the same form as the alpha's handover disk for `install.conf`). Lines `key = value`: `approval key` (up to two), `approval key end` (the R10 end date, `YYYY-MM-DD`, required when an approval key is a software key), `admin key` (any number), `departures need approval` (`yes`/`no`), `unencrypted root` (`refuse`/`accept`), `test efi variable` (`yes`; test hook for T6 only). Any line that does not parse, or a key of a type the question does not accept, stops the setup before anything is applied: nothing changes, nothing is locked, the boot goes on with everything off.
  - Console: a first screen that waits 600 seconds for Enter. Without an answer, the boot goes on with everything off (no SSH, departures need an approval, no approval key) and the setup runs again at the next boot; nothing is locked. With Enter: one screen per question, each with its explanation and default, then a summary and "Apply these settings? [yes]".
  - Applying: approval keys into `/etc/pukara/approval/allowed_signers` (`ssh-keygen` allowed-signers form, identity `approver`, namespace `pukara-approval-v1`); administrator keys into `/etc/pukara/ssh/authorized_keys/root`, a PukaraBSD block placed first in `/etc/ssh/sshd_config` (FIDO key types only, `PubkeyAuthOptions verify-required touch-required`, no password or keyboard-interactive authentication, `AuthorizedKeysFile` the file above), `sshd` enabled in `rc.conf.local` and started from `/etc/rc.firsttime` (which `/etc/rc` runs after the securelevel is raised, so `sshd` never listens at securelevel 0). Records: `/etc/pukara/setup/answers` (what was chosen, key fingerprints), `/etc/pukara/setup/departures` (the BN choice when off, interim software approval keys with their end date, an accepted unencrypted root), and the marker `done` (date, securelevel at the time, console or answer file). Then `chflags schg` on the records, the key files, `sshd_config` and the directory `/etc/pukara/setup`.
- **`/etc/rc.securelevel`** (alpha's, in the site set): one call added before the securelevel is raised.
- **`install.site`** (alpha's): adds what it can undo of section 7.4: removes `wxallowed` from every line of `/etc/fstab` (R11: "keep wxallowed off every file system the host runs from"); removes OpenBSD's keys from `/etc/signify`; replaces `/etc/installurl` with `file:///var/empty/pukara-no-mirror`, so that `sysupgrade`, `syspatch` and `pkg_add` fail instead of falling back to `cdn.openbsd.org` as they do when the file is missing; deletes `efi/BOOT/BOOTIA32.EFI` from the EFI system partition of the root disk (or of its softraid chunks). `/usr/mdec/BOOTIA32.EFI` stays: `installboot` fails without it. It already removes `/etc/rc.firsttime` (no `fw_update`, no `syspatch -c`) and adds `noexec`.
- **`/usr/pukara/libexec/efivar.pl`**: writes and reads a UEFI variable through `/dev/efi` (the image has no compiler). Used by the setup only for `test efi variable = yes`.
- **Harness (`make-image.py`)**: `--answers FILE` attaches a raw tar disk holding `FILE` as `pukara-setup.conf` at the first boot; `--keep-prefirstboot` keeps a copy of the installed disk and its UEFI variables from before the first boot, for T6 and T7.
- **Test keys** are made for these tests only: software keys with `ssh-keygen`; FIDO2 public keys built from random bytes in the `sk-ssh-ed25519@openssh.com` wire format (a valid public key with no token behind it). No real key.

## Environment

- Host: 16 processors, 30 GB, no hardware virtualization; QEMU under TCG. Guests have no network device. Every QEMU run under `vmslot`, timeouts scaled (`--timeout-scale 3`).
- Trial `inst-firstboot` (`mktrial`): its own `PUKARA_BUILD` with a copy of the alpha release, the test keys, copy-on-write layers over the shared builder images. Harness fix needed as in `inst-asis`: the two upstream `SHA256.sig` symlinks replaced by copies (signify refuses to open a symlink).
- Release: the alpha's kernels, ramdisk and base sets unchanged; the site set remade by `make-release.py` from the trial's `scripts/alpha/site` (and the userland binaries of the alpha's site set). Medium: `make-image.py medium`; its tampered twin has one byte of `site80.tgz` flipped.
- UEFI Secure Boot (OVMF) with only the test PK, KEK and db enrolled; serial console `com0` at 115200.
- OpenBSD 8.0 source for reading: `distrib/miniroot/install.sub` (line numbers below), `etc/rc`, `sys/dev/efi/efi.c`, `usr.sbin/installboot`, `usr.sbin/sysupgrade`, `usr.sbin/fw_update`.
- Drivers: option 2's drivers (`tests/` of `opt2-alpha-as-is`), copied beside this plan, plus `t2-firstboot.py`, `t67-firstboot.py`.

## Test cases

Every result is PASS, FAIL, BLOCKED (with the reason) or NOT RUN. Evidence: log paths and run stamps in `results.md`.

### T1 Unattended install, then the first boot, from an answer file
- **Steps.** `make-image.py medium`; `make-image.py install --answers t1.conf --keep-prefirstboot` with the alpha's response file and an answer file giving two approval keys (one FIDO2 public key, one software key with an end date), one FIDO2 administrator key, `departures need approval = yes`.
- **Expected.** Installer exits 0, every set verified; the first boot asks for the passphrase, the setup runs from the answer file without a question, prints its screens and summary, applies, locks, and the boot reaches `login:`.
- **Pass.** All of the above. The response-file lines that only work around the installer are listed (unchanged from option 2: the installer is the same).

### T2 Interactive install over the serial console, Enter only; the setup at the first boot with Enter only
- **Steps.** Driver `t2-interactive.py --select-site`: the installer with Enter everywhere it is accepted (the forced answers recorded as in option 2), plus `+site*` at "Set name(s)?" (without it there is no `install.site` and no setup; option 2's T2 is the run without it). Then driver `t2-firstboot.py`: boot the installed disk with nothing attached and press Enter at every setup question; when the setup stops the boot, record the screen, boot again and type the one answer it requires; keep every screen.
- **Expected (prediction).** The installer part is option 2's: Enter alone cannot finish (host name, root password, set location, INSTALL.amd64, time zone) and the disk is not encrypted (default no). The setup: the gate, the verification screen, then the unencrypted-root screen whose default stops the boot; on the second boot `accept` goes on; the approval-key, SSH-key and approval-of-departures questions take their defaults (none, none, yes); summary; locked. `sshd` off.
- **Pass.** As option 2's T2: no answer typed beyond Enter for anything PukaraBSD needs, our questions shown with explanations and safe defaults, PukaraBSD branding on the setup screens, the result encrypted with `sshd` off. Predicted FAIL on two counts that option 3 cannot reach: the site set is not selected by Enter, and the disk is not encrypted by Enter. What option 3 does instead (stop and explain) is recorded.

### T3 A tampered set is refused before the target disk is written
- **Steps.** Option 2's driver `t3-tamper.py` on this trial's tampered medium: hashes of the target before boot (h0), at the ramdisk shell (h1, positive control) and after the refusal (h2); the target's extents; the shell's `mount`, `disklabel`, `bioctl` after the refusal.
- **Expected.** Exactly option 2's result (same installer): refusal printed, nothing unpacked, but the disk partitioned, encrypted, formatted and mounted before the first "Verifying" line. Option 3 has nothing that runs before the sets are verified.
- **Pass.** Refusal printed, nothing unpacked, AND h2 == h0.

### T4 The answers reach the system
- **Steps.** On the T1 system (`pkrsession` after T1, `t45-checks.sh`): `/etc/pukara/setup/*`, `/etc/pukara/approval/allowed_signers` (also: a message signed on the host with the software test key verifies on the guest with `ssh-keygen -Y verify -n pukara-approval-v1 -I approver`; a message signed with another key does not), `/etc/pukara/ssh/authorized_keys/root`, `sshd -T`, `rcctl get sshd flags`, `sshd` running and listening, flags (`ls -lo`). On the T2 system: the same, expecting no keys and `sshd` off. Negative case `t4-bad.conf` (an `ssh-rsa` administrator key): the setup stops before applying anything, `sshd` stays off, nothing is locked.
- **Pass.** T1: approval keys stored in the broker's form and usable for verification; administrator key installed; `sshd` running with key-only FIDO settings; BN recorded; the interim software key recorded with its end date; a summary was shown. T2: nothing stored, `sshd` off. Bad answer file refused without changes. Not testable: a login with a FIDO2 key (no token or emulator here).

### T5 Side effects, each checked on the installed system
- **Steps.** `t45-checks.sh` on the T1 system: `/etc/fstab` and `mount` (`wxallowed`, `noexec`), `/etc/installurl`, `/etc/signify`, the EFI system partition's files with hashes, `/usr/mdec/BOOTIA32.EFI`, `/etc/rc.firsttime`, root's mail, `grep -r openbsd.org /etc`, what `sysupgrade -n`, `syspatch -c` and `fw_update -n -v` try to reach. From the T1 transcript: `fw_update` during the install, the closing message.
- **Expected.** No `wxallowed`; `noexec` on `/tmp`, `/home`, `/var`; `installurl` is the fail-closed URL and `sysupgrade`/`syspatch` fail on it; only our key in `/etc/signify`; no `BOOTIA32.EFI` on the ESP (still in `/usr/mdec`). Not reachable by option 3: `fw_update` runs during the install before `install.site` (lines 3028-3032; no network here, so it found nothing); `fw_update` keeps its own URL (`firmware.openbsd.org`); the closing message still says OpenBSD and promises mail that is not sent (the alpha deletes `rc.firsttime`); the installer's "INSTALL.amd64 not found" question (the medium has no such file).
- **Pass.** Every item of section 7.4 absent from the installed system, or named here as out of option 3's reach.

### T6 The setup stage runs exactly once, before the securelevel rises
- **Steps.** Driver `t67-firstboot.py` on a layer over the pre-first-boot disk kept by T1: first boot with an answer file that sets `test efi variable = yes`; the setup's log must show `kern.securelevel=0` and the UEFI write succeeding (efi.c refuses `EFIIOC_VAR_SET` when `securelevel > 0`, line 257); after login: `kern.securelevel` is 2, the same UEFI write fails with `EPERM`, the marker and records are `schg`, `rm` and `chflags noschg` on the marker fail with `EPERM`, running `pukara-setup` by hand refuses. Second boot (answer disk still attached): the setup prints its one "done" line and asks nothing; the log shows one run. On the host: the variable's name is in the guest's UEFI variable store.
- **Positive control.** The UEFI write at securelevel 0 succeeds (also shown in option 2's T6 in single-user mode).
- **Pass.** All of the above.

### T7 A verification screen
- **Steps.** `t67-firstboot.py --inject`: on a fresh layer over the pre-first-boot disk, a single-user boot removes the `schg` flag of one listed file (`/usr/bin/banner`); then a normal boot with the T1 answer file.
- **Expected.** The setup's verification screen names `/usr/bin/banner`, says that the system does not match its release and that setup is not done, and halts; nothing is applied or locked.
- **Positive control.** T1's first boot (no injection) passes the same screen.
- **Pass.** The boot stops with a clear message naming the file; nothing locked.

### T8 Costs
- **Measure.** Lines changed in OpenBSD files (`install.sub`: the alpha's four; `/etc/rc`: none expected); lines of our files (`pukara-setup`, the additions to `install.site` and `rc.securelevel`, the harness); ramdisk space used (none expected: nothing is added to the ramdisk); size of the site set; the release merge (does the alpha's `install.sub` edit still apply to current OpenBSD; does anything of option 3 depend on `install.sub` or `/etc/rc` internals: the order of `rc.securelevel`, the securelevel default and `rc.firsttime` in `/etc/rc`).

### T9 The upgrade path
- **Steps.** Option 2's driver `t9-upgrade.py` on a layer over the T1 system: (U)pgrade with Enter; then unlock from the installer's `!` escape and go on with the defaults; if it ends, boot the result once (the setup marker, verification, securelevel). Also `sysupgrade -n` (T5).
- **Expected.** As option 2: the installer offers no root disk while the volume is locked and nothing PukaraBSD says that upgrades are not supported; option 3 cannot refuse an upgrade (`install.site` does not run in an upgrade, and an `upgrade.site` would run only after the sets are unpacked). The next boot: the setup is locked and does not run again.
- **Pass.** The upgrade path is refused with a clear message, or leads to a system that still verifies. Predicted FAIL.

## What cannot be tested here
- A login or an approval with a FIDO2 key: no token and no emulator in this environment (the keys are stored and checked for form; a software key shows the broker's file works).
- Contacts to openbsd.org on a network: guests have no network; what each tool would contact is read from its output and its source.
- 32-bit UEFI firmware (`BOOTIA32.EFI` is checked as a file only).
- The 600-second console gate with nobody there: run once, unshortened, if time allows (a boot of the pre-first-boot disk with no answer file and no input: the boot must go on with everything off and the setup not locked); otherwise NOT RUN. The drivers press Enter at the gate.
