# Installer, option 1: one hook in OpenBSD's installer and `pukara.sub`: test plan

Written on 2026-12-03, before the implementation, on the branch `trial/inst-hook`
(made from the alpha commit `d48e75f`). Track prefix `inst-hook`. The results go
in `results.md` beside this file.

## The option, in the audit's words

Third audit, section 7.2 ("Our customizations on the setup screens"), the
recommended mechanism:

> - **One hook in OpenBSD's installer.** One file of our own, `pukara.sub`, goes into the install ramdisk.
>   - `install.sub` reads it once its own functions are defined (after line 3691). Nothing has been asked by then, so it serves interactive and unattended installs alike.
>   - One call, `pkr_questions`, goes after the root disk is chosen and before anything is written to it (between lines 3226 and 3228).
> - **Our defaults, in `pukara.sub`:** our release key; our kernels and the site set selected by default, so no `+site*` answer is needed; no xenodm question; no calls to openbsd.org; our disk layout, with the workspace file system (AB); no upgrades until the update path exists.
> - **New questions.** Each has a response-file answer and a safe default. The FIDO2 public keys for approvals, up to two (AJ). The keys for administration over SSH (AG). Whether departing from a default needs an approval (BN), with the explanation plan 01 asks for. The approval path (Q) is shown rather than asked, until paths 2 and 3 exist.
> - **Two upstream defaults, changed in place:** `sshd` off (line 2245, now "yes") and disk encryption on (line 3133, now "no").
> - **The answers reach the new system** through the installer's own copy of `/tmp/i/*.conf` into `/mnt/etc` (lines 3392 to 3394). `install.site` then checks them and writes the `sshd` and broker configuration.
> - **Size.** About nine lines change in OpenBSD's files. They are kept as a patch in `patches/` against `distrib/miniroot` and applied without fuzz. [...] Until then, the same patch and `pukara.sub` go into the ramdisk's copy, as the alpha's edits do today, but from files under review rather than inline edits.

With the section 7.3 complements:

> - **A verification screen.** The last step of `install.site` runs the four gates and the boot test's checks, and stops the install on a failure. They run once more at first boot.
> - **A first-boot setup stage, run once from `/etc/rc.securelevel` before it raises the securelevel.** After that point nothing can write EFI variables (`sys/dev/efi/efi.c`), make a file system or change the pf rules. It runs without input by default, and an immutable marker locks it afterwards.

And the section 7.4 fixes ("Fix whatever is chosen"): verify the sets before
touching the target disk; remove OpenBSD as a trust anchor (its keys in
`/etc/signify`, `installurl`, `fw_update` during the install, the installer's
calls to openbsd.org); stop the installer adding `wxallowed`; ship an
`INSTALL.amd64`; remove the `BOOTIA32.EFI` that `installboot` puts back; fix the
closing message, which promises mail that is never sent; write `noexec` in the
installer's own fstab step.

## What it must achieve

1. OpenBSD's text installer keeps working, interactive and unattended, with our
   defaults, our branding where section 7.2 allows it, and our new questions,
   each answerable from a response file and with a safe default.
2. A changed set is refused before the target disk is written.
3. The answers reach the installed system: administration keys and `sshd` only
   when keys are given, and then key-only; approval keys stored where the
   broker reads them; the BN choice recorded and shown.
4. The 7.4 side effects are gone, checked on the installed system.
5. The verification screen stops a bad install; a good one passes.
6. The first-boot stage runs once, at securelevel 0, before the raise, and is
   locked afterwards.
7. The cost in OpenBSD's own files stays small and merges without fuzz, or fails
   loudly where upstream moved.
8. Upgrades are refused.

## Environment

- Host: 16 processors, no hardware virtualization: QEMU under TCG, UEFI
  (OVMF) with Secure Boot on and only the alpha's test keys enrolled, no
  network device in any guest. Every guest runs under `vmslot` (or `kbuild`).
- Builds: the trial's own `PUKARA_BUILD` (`build/trials/inst-hook/build`).
  The ramdisk, the release, the medium and the images are rebuilt there from
  this branch: `make-ramdisk.sh` (patched `install.sub`, `pukara.sub`), then
  `make-release.py` with the alpha's kernels (`bsd`, `bsd.mp` of the alpha
  release), the alpha's prototype userland plus the new `pukara-efivar` tool,
  then `make-image.py medium` and `install`.
- Upstream sources: `distrib/miniroot/` and `sys/dev/efi/efi.c` from the
  verified 8.0 tarballs (`build/upstream/src.tar.gz`, `sys.tar.gz`, hashes
  checked against `upstream/SHA256.lock`). For the merge test, the local
  8.0-current reference clone (`openbsd-src/` at `5da2b32c6c8`), whose
  `install.sub` is revision 1.1294 against 8.0's 1.1292.
- Test keys only: approval and administration public keys made on the host
  with `ssh-keygen` for this trial, plus one hand-made `sk-ssh-ed25519`
  public key (a well-formed FIDO2 public key with no token behind it), since no
  FIDO2 token is available.

## Test cases

Each result is PASS, FAIL, BLOCKED (with the reason) or NOT RUN. Evidence is a
log path and a run stamp, with the lines that show it.

### T1: unattended install answering every question, then the first boot

Steps: `make-image.py install` with a response file that answers every
question, OpenBSD's and ours: approval key 1 (the `sk-ssh-ed25519` key),
approval key 2 (a software `ssh-ed25519` key), `Start sshd(8) by default =
yes`, one administration key, the BN question (`yes`), the disk that holds the
sets, root disk, encryption with a passphrase. No line for `+site*` and none
for "INSTALL.amd64 not found". Then the first boot to a root shell.

Expected: the installer exits 0; the transcript shows the set verification
before the first `fdisk`/`bioctl` line, our questions answered from the file,
the verification screen with every check passing, and our closing message; the
first boot reaches login with the first-boot stage's output on the console.

Pass: installer exit 0, verification screen "all checks passed", login reached.

### T2: interactive install over the serial console, Enter only

Steps: boot the medium, choose `(I)nstall` at the ramdisk prompt, then an
expect driver answers every question with Enter. It types only what has no
default and cannot have one: the root password (twice) and the disk passphrase
at `bioctl`'s prompt (twice), sent without logging. The driver fails on a
question asked more than three times in a row (a question with no usable
default). At the end, Enter at "Exit to (S)hell, (H)alt or (R)eboot?" reboots;
the disk is then booted once.

Expected and pass, from the transcript and the first boot:
- our questions appear with their explanations and safe defaults (`[none]`
  for keys, `[yes]` for BN), and the approval path (Q) is shown, not asked;
- PukaraBSD appears in the ramdisk's welcome, our questions and the closing
  message; OpenBSD stays in the first kernel line, the GPT partition type
  and `uname -s` of the installed system;
- the defaults give a secure system: `/` on a CRYPTO volume, `sshd_flags=NO`,
  no `sshd` process, no administration key, BN approval on.

### T3: a changed set is refused before the target disk is written

Steps: `make-image.py check-tamper` with the medium whose site set has one
byte changed after signing. The target is a raw sparse file; its SHA-256 and
allocated size are taken before and after. Positive control: the same harness
and target procedure with the good medium, which must install and change the
hash.

Expected: the installer refuses the set (a `signify -C` FAIL line for
`site80.tgz` and our refusal message) before any `fdisk`, `disklabel` or
`bioctl` runs; exit status non-zero; target hash and allocation unchanged. In
the control, the install succeeds and the hash changes.

Pass: both halves as expected.

### T4: the answers reach the installed system

On the T1 image (keys given) and the T2 image (no keys), in a root shell:
- administration keys: in `/root/.ssh/authorized_keys` only when given; `sshd`
  runs only when given; `sshd -T` shows `passwordauthentication no`,
  `kbdinteractiveauthentication no`, `permitrootlogin prohibit-password`; an
  SSH login to `127.0.0.1` with the test private key succeeds and a password
  login is refused (positive and negative control on the same daemon);
- approval keys: both in `/etc/pukara/approval/allowed_signers` with the
  broker's namespace, each parsed by `ssh-keygen -l`, the file immutable;
- the BN choice recorded in `/etc/pukara/install-answers`, with the
  departures (software approval key, `sshd` listening);
- a summary of these shown at first boot (console text).

Pass: all of these on both images as the answers say.

### T5: the side effects fixed, checked on the installed system

- no `wxallowed` in `/etc/fstab` or in `mount` output;
- `noexec` on `/tmp`, `/home`, `/var`, written by the installer itself: the
  install transcript's own mount lines (before `install.site` runs) already
  show `noexec`, and `install.site` no longer edits the fstab;
- no `fw_update`, `installurl` or openbsd.org contact: in the effective
  installer code (patched `install.sub` plus `pukara.sub`) every remaining
  reference is listed and shown unreachable or neutralised; at run time no
  `/tmp/i/cgiinfo` or `httplist`, no fw_update output, no `/etc/installurl`,
  no `/etc/rc.firsttime` on the new system;
- `/etc/signify` holds our key and none of OpenBSD's;
- `INSTALL.amd64` is in the medium's set directory, listed in the signed
  `SHA256`, and the installer did not ask "INSTALL.amd64 not found";
- the EFI system partition holds no `BOOTIA32.EFI`, and each `BOOTX64.EFI`
  on it is our signed loader;
- the closing message names PukaraBSD and promises no mail.

Pass: every item.

### T6: the first-boot stage runs exactly once, before the securelevel rises

- In the stage (first boot console): the securelevel printed is 0; the stage
  writes an EFI variable with `pukara-efivar` (base has no tool for it; a
  60-line program using `EFIIOC_VAR_SET`, in the site set and on the
  verification list) and reads it back.
- After boot, as root at securelevel 2: the same write is refused with EPERM
  (`efi.c` line 257). Positive control: the identical call succeeded inside the
  stage, and the variable written there is still readable (reads are allowed
  at any level). A second level-0-only action is recorded too: clearing `schg`
  on a scratch file inside the stage.
- Locked: on later boots the stage prints that it is done and does nothing;
  the marker is `schg`; `rm` and `mv` of the marker as root fail with EPERM,
  while the same on an unflagged file in the same directory succeed.

Pass: all of these.

### T7: the verification screen stops a bad install

Steps: a variant release whose site set's `install.site` leaves one listed
file (`/bin/ls`) without `schg`, signed with the test key, on its own medium;
install it unattended. Positive control: the clean install of T1.

Expected: the verification screen names the unflagged file, prints that the
install is stopped, `install.site` fails, the installer exits non-zero and
prints "install.site failed". In the control, the screen passes.

Pass: both.

### T8: costs

- lines changed in OpenBSD's own files: the patch's diffstat, hunks, added
  and removed lines;
- size of `pukara.sub` (lines, bytes) and of the other new files;
- free space left in the ramdisk (`df` in the ramdisk job, before and after);
- merge: `patch --dry-run -F0` against pristine 8.0 `distrib/miniroot`
  (must apply) and against the 8.0-current clone (a newer `install.sub`), with
  what fails and why;
- install time against the alpha's (the extra read of the sets).

Pass: measured and reported (the 8.0 dry run must apply cleanly).

### T9: the upgrade path is refused

Steps: boot the medium with an installed disk attached through a throwaway
layer, choose `(U)pgrade` at the ramdisk prompt; then from the ramdisk shell
run `upgrade -af` with a response file. Check the layer afterwards.

Expected: a clear refusal both times, exit non-zero, nothing written (no data
in the throwaway layer). Also: the silent probe `/upgrade -ax` that the
ramdisk runs at every boot prints nothing.

Pass: refusal both times, nothing written.

### Tests of this option's own mechanism

- **H1, the hook fails closed.** In the ramdisk shell, with `/pukara.sub`
  moved away, `install` must stop at once with an error and never reach a
  question. Positive control: with the file back, it asks the first question.
- **H2, key validation in the ramdisk.** In the ramdisk shell, source
  `install.sub` with `FUNCS_ONLY=1` and then `pukara.sub`, and feed the key
  checker good keys (each accepted type) and bad ones (unknown type, a blob
  that names another type, bad characters, too long, an RSA key). In
  unattended mode a bad key in the response file stops the install.
- **H3, regression.** `boot-test.sh` on the T2 image (the default install):
  the alpha's gate must still pass.

## Positive controls

T3 (a good medium changes the target), T4 (key login succeeds before the
password login is refused), T6 (the EFI write succeeds at level 0 before it is
refused at level 2; unflagged files can be removed), T7 (a clean install passes
the screen), H1 (the installer starts when `pukara.sub` is present).

## What cannot be tested here, and why

- **FIDO2 signatures and the proof of approval keys at first boot** (section
  7.3, `ssh-keygen -Y sign`): no FIDO2 token in this environment, and proving a
  key needs the person holding it. The installer stores and checks the public
  keys only. BLOCKED.
- **Branding that needs C** (the boot menu's "OpenBSD", `\EFI\OPENBSD`, the
  loader's banner): section 7.2 says these need small C patches; they are not
  part of this shell hook. NOT RUN, listed in the results.
- **Our disk layout with the workspace file system (AB):** no specification
  names its mount point or size yet; adding one is a separate decision.
  NOT RUN unless time allows, and then reported as an extra.
- **Secure Boot enrolment (AD) in the first-boot stage:** test machines only,
  and off by default; out of this option's scope.
- **Network paths** (HTTP sets, autoinstall over DHCP): guests have no network
  device by design. The code paths are checked by reading them (T5).
- **Real hardware** and hardware virtualization: none here.
