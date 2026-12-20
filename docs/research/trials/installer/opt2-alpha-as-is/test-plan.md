# Test plan: installer option 2, the alpha's installer as it is (baseline)

Written on 2026-12-03 on the branch `trial/inst-asis`, made from `d48e75f`, before any test of this option was run. Track `inst-asis`. Nothing is implemented for this option: it is the alpha as it stands, measured on the common suite of the installer decision (third audit, section 7) so that options 1 and 3 can be compared with it.

## The option, in the audit's words
Section 7.1 of `docs/plans/third-audit.md`, "Today":
> - **The installer.** OpenBSD's text installer runs from OpenBSD's install ramdisk. Only two things in it are changed: the key, and its refusal to install unverified sets.
> - **The answers.** A response file answers every question. The alpha needed workarounds:
>   - the GPT question answered twice;
>   - the console speed;
>   - where the sets are;
>   - `+site*` to pick the site set;
>   - "INSTALL.amd64 not found".
> - **Hardening.** Our site set's `install.site` hardens the new system afterwards: immutable flags, `noexec` on three mounts, and no `rc.firsttime`.

The brief: "OpenBSD's installer, changed only in its key and its refusal of unverified sets. Our site set's `install.site` hardens the system afterwards. Make no change: run the common suite against it, to show what it does today."

## What a sound installer must achieve (the yardstick for every option)
From section 7.2 (the recommended customizations), 7.3 (complements) and 7.4 ("Fix whatever is chosen"), and decisions AF, AG, AJ, AP, BN and plan 13:
1. An unattended install from a response file, and an interactive one whose defaults (Enter only) give a secure system: root disk encrypted (AF), `sshd` off (AG), PukaraBSD's own set installed.
2. PukaraBSD's questions asked, each with an explanation and a safe default: approval keys (AJ), SSH administration keys (AG), whether departing from a default needs an approval (BN, with plan 01's explanation).
3. No set unpacked unless it verifies, and nothing written to the target disk before the sets have verified (7.4, first item).
4. OpenBSD removed as a trust anchor: its keys, `installurl`, `fw_update` during the install, calls to openbsd.org; no `wxallowed`; `noexec` written by the installer itself; an `INSTALL.amd64`; no `BOOTIA32.EFI`; a truthful closing message (7.4).
5. Setup that runs once, before the securelevel rises, and is locked afterwards (7.3).
6. A verification step that stops on a failure with a clear message (7.3).
7. Small, mergeable changes to OpenBSD's own files (AP, 7.2 "Size").
8. No upgrade until an update path exists (7.2, 7.5 findings 5, 12, 37).

For option 2 the expected results below are predictions from reading OpenBSD 8.0's `distrib/miniroot/install.sub` (from the verified `build/upstream/src.tar.gz`) and the alpha's scripts. They are not results: every test is run.

## Environment
- Host: 16 processors, 30 GB, no hardware virtualization; QEMU under TCG. Guests have no network device. Every QEMU run under `vmslot`, timeouts scaled (`--timeout-scale 3`).
- Trial `inst-asis` (`mktrial`): its own `PUKARA_BUILD` with a copy of the alpha release made at `a58953c` (`build/release/report/provenance.txt`), the test keys, copy-on-write layers over the shared builder images.
- The medium: `make-image.py medium` in the trial, from OpenBSD's verified `install80.img`, carrying the alpha's `bsd.rd` (ramdisk changed by `scripts/alpha/jobs/ramdisk.sh`: four lines of `install.sub` and the key), our sets and our signed loader. Its tampered twin has one byte of `site80.tgz` flipped.
- UEFI Secure Boot (OVMF) with only the test PK, KEK and db enrolled, serial console `com0` at 115200.
- OpenBSD 8.0 source for reading: `distrib/miniroot/install.sub` of `src.tar.gz` (line numbers below are of that file), `etc/rc`, `sys/dev/efi/efi.c` of `sys.tar.gz`, `usr.sbin/sysupgrade`, `usr.sbin/fw_update`, `usr.sbin/installboot`.
- Test drivers (committed beside this plan, under `tests/`): Python drivers that use the alpha's `guest.py`, `make-image.py` and the trials' `pkrsession.py`. They change nothing in the installer, the sets or the image build.

## Test cases
Every result is PASS, FAIL, BLOCKED (with the reason) or NOT RUN. Evidence: log paths and run stamps in `results.md`.

### T1 Unattended install with a response file, then the first boot
- **Steps.** `vmslot make-image.py medium`, then `vmslot make-image.py install` (its response file is the alpha's, in `make-image.py`, `response_file`). Keep the installer transcript (`build/work/image/install-transcript.txt`) and the first boot's facts (`firstboot.txt`).
- **Expected.** The installer exits 0 having verified every set under the test key; the first boot asks for the disk passphrase, reaches `login:`; `sshd` flags `NO`; `/` on a softraid CRYPTO volume; `/tmp`, `/home`, `/var` mounted `noexec`.
- **Pass.** All of the above. Also recorded: each response-file line that exists only to work around the installer (the five of section 7.1).

### T2 Interactive install over the serial console, Enter only
- **Steps.** Driver `tests/t2-interactive.py`: boot the medium with a fresh target disk (Secure Boot on), choose `(I)nstall`, and press Enter at every question. Where the installer refuses an empty answer or asks the same question again, type the least it accepts (a host name, a root password twice, `yes`, a time zone) and record each such answer. Keep the full console transcript. Then boot the installed disk once and look: questions and branding seen, `sshd`, listening sockets, encryption, which sets were installed, the securelevel, load-time verification, `rc.firsttime`.
- **Expected (prediction).** Enter alone cannot finish: the host name has no default (`ask_until`, line 3175), the root password must be set (3196-3199), "INSTALL.amd64 not found" defaults to no and sends the installer back to the set location (1671-1673), and the time zone may have no default. With those typed: no PukaraBSD question, the installer says OpenBSD throughout, the root disk is not encrypted (default `no`, line 3133), `sshd` is on (default `yes`, line 2245), and the site set is not selected (it is not in `DEFAULTSETS`, lines 3684-3690), so no `install.site`, no `rc.securelevel`, no verification list.
- **Pass.** No answer typed beyond Enter for anything PukaraBSD needs; our questions shown with explanations and safe defaults; PukaraBSD branding on the setup screens; the result encrypted with `sshd` off.

### T3 A tampered set is refused before the target disk is written
- **Steps.** Driver `tests/t3-tamper.py`: make a fresh 24G target; hash its guest-visible content (`qemu-img convert -O raw` piped to SHA-256) and list its allocated extents (`qemu-img map`). Boot the tampered medium with the response file; at the ramdisk shell, before the installer starts, hash the target again (read-only, `-U`). Run the installer; after it stops, record its verification lines, `mount`, `ls -A /mnt`, `disklabel`, `bioctl softraid0`; power off; hash and map the target again; read the first sectors (protective MBR, the GPT header "EFI PART").
- **Positive controls.** (a) The hash taken at the ramdisk shell equals the one before boot: booting the installer alone writes nothing, so a changed hash afterwards comes from the installer. (b) T1: the untampered medium installs, so the refusal comes from the changed byte.
- **Expected.** The installer prints "Checksum test for site80.tgz failed. PukaraBSD installs no unverified set." and unpacks nothing. The audit's claim, that today's installer partitions and formats the disk before it verifies the sets, predicted true by the code: `encrypt_root` (3228), `configure_disk` (fdisk, disklabel, `newfs` at 537), `mount_fs` (3303) all come before `install_sets` (3310).
- **Pass.** Refusal printed, nothing unpacked, AND the target's hash unchanged. The claim is confirmed or refuted by the hashes, the map and the disk's contents.

### T4 The answers reach the system
- **Steps.** On the T1 image (one `pkrsession` boot): `/root/.ssh/authorized_keys`, `rcctl get sshd flags`, `sshd -T` (password and key settings), anything under `/etc/pukara` that holds approval keys or a BN choice, `/var/log/install.resp*`, and the end of the install transcript (a summary).
- **Expected.** No question exists for approval keys or the BN choice, so nothing is stored; SSH administration keys only through the installer's own root key question (autoinstall only); no summary beyond "CONGRATULATIONS!".
- **Pass.** Admin keys and `sshd` only if given; approval keys stored for the broker; the BN choice recorded; a summary shown.

### T5 Side effects, each checked on the installed system
- **Steps.** On the T1 image, one boot, a script that records: `/etc/fstab` (`wxallowed`, `noexec`); the installer's own mount lines in the transcript (were `noexec` there at install?); `fw_update` in the transcript and `/etc/rc.firsttime`; `/etc/installurl`; every mention of openbsd.org in `/etc` and what `sysupgrade -n` would contact (no network: the URL it tries); `/etc/signify`; the ESP's files (mount `msdos` read-only, `BOOTIA32.EFI`); `INSTALL.amd64` on the medium (the prompt in the transcript); the closing message in the transcript and `/var/mail/root` after first boot.
- **Expected.** `wxallowed` on `/usr/local`; `noexec` added afterwards by `install.site`, not by the installer; `fw_update` run during the install (no network, so it fails) and queued, then removed with `rc.firsttime`; `installurl` names `https://cdn.openbsd.org/pub/OpenBSD`; OpenBSD's keys present; `BOOTIA32.EFI` present; the "read your mail" promise with no mail.
- **Pass, per item.** The 7.4 fix in place.

### T6 The setup stage runs once, before the securelevel rises
- **Option 2 has no such stage.** Record what `rc.firsttime` would see if it ran, and at what securelevel.
- **Steps.** Driver `tests/t6-firsttime.sh` with two `pkrsession` boots on a layer over the T1 image: (1) single-user (securelevel 0): write an EFI variable through `/dev/efi` (ioctl `EFIIOC_VAR_SET`, from a Perl helper, `tests/efivar.pl`, since the image has no compiler) and read it back; plant a probe `/etc/rc.firsttime`. (2) normal boot: the probe, run by `/etc/rc`, records `kern.securelevel`, the vexec mode, which daemons are already running, and the same EFI write's errno. The host's copy of the variable store is searched for the variable's name afterwards.
- **Positive control.** The EFI write at securelevel 0 succeeds and is read back (and found in the variable store file), so a refusal later is the securelevel's (`efi.c` line 257: `securelevel > 0` gives `EPERM`).
- **Expected.** `rc.firsttime` runs at securelevel 2, after `sshd` and the network daemons would have started (`etc/rc` 636-679); the EFI write there gives `EPERM`.

### T7 A verification screen
- **Steps.** (a) By reading: what `install.site` does when `chflags schg` fails (counts, exits 0). (b) Injected failure: in the same single-user boot as T6, clear `schg` on one listed file (`/usr/bin/banner`); then the normal boot: does anything stop the boot, or print a clear message? (c) The T2 install, where the whole site set is missing: does anything stop the install or the first boot?
- **Positive control.** `check-immutable.sh` run by hand in the normal boot names `/usr/bin/banner`, so the failure was there to be found.
- **Pass.** The install, or the first boot, stops with a clear message.

### T8 Costs
- **Measured.** Lines changed in OpenBSD's own files (`install.sub.diff` of the ramdisk job; the ramdisk's `/etc/signify`); the size of our own files (`wc -l` of `ramdisk.sh`, `make-ramdisk.sh`, `install.site`, `rc.securelevel`, `image-medium.sh`, the response file); ramdisk space before and after (`ramdisk-df.txt`); how a new OpenBSD release would merge: the four whole-line patterns of `ramdisk.sh` applied to the `install.sub` of the 8.0-current reference clone (`openbsd-src/`, `5da2b32c6c`), and the size of the upstream churn between the two.

### T9 The upgrade path
- **Steps.** Driver `tests/t9-upgrade.py`: on a throwaway layer over the T1 disk, boot the medium and choose `(U)pgrade`; record what it offers. Then from the installer's shell unlock the volume (`bioctl -c C -l sd0a softraid0`, passphrase from the trial's secrets, sent without logging) and run `upgrade` with a response file; record whether it proceeds, what it verifies and what it writes. On the installed system: `sysupgrade -n` (what it would fetch, from where, with which key).
- **Expected.** Not refused by design. Without unlocking, the encrypted root is not offered (only by accident of `get_dkdevs_root`); unlocked, the upgrade proceeds; `sysupgrade` would contact `cdn.openbsd.org` and trust OpenBSD's key.
- **Pass.** Upgrades are refused, with a message, until the update path exists.

## What cannot be tested here
- Any contact with openbsd.org: guests have no network device. What `fw_update` and `sysupgrade` would contact is shown by the URL they try and by the source; the contact itself is BLOCKED.
- 32-bit UEFI firmware (the only use of `BOOTIA32.EFI`): QEMU's OVMF here is 64-bit. Only the file's presence is checked.
- Real hardware, FIDO2 tokens: not needed for option 2's tests (it asks no key question).
