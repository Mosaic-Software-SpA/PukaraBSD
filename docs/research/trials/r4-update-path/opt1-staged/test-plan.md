# R4 option 1: updates staged while running, applied in early boot — test plan

Trial `r4-staged`, branch `trial/r4-staged` from `d48e75f`. Written before the implementation, on 2026-12-03. Test keys only.

## 1. The option, in the audit's words

Third audit, R4 ("The update path before enforcement on a staff machine", findings 3 to 5), option 1:

> **Updates staged while the system runs, and applied in early boot by the verified chain before the securelevel rises (recommended).** For: it works with flagged files and securelevel 2. Against: a reboot for each update.

Second audit, finding 5, option 1, which it comes from:

> Updates are staged while the system runs and applied in early boot by the verified chain, before the securelevel rises: verified against the release key built into the verifying stage, never one read from the disk, with no way to continue unverified (recommended). [...] For: no privileged writer exists on a running system; one place to get right. Against: a reboot for every erratum, and each reboot stops every cell (finding 33).

Finding 3 adds what a signed object must carry against rollback: a release sequence number that only rises.

## 2. What the option must achieve

1. A flagged (`schg`) file listed for load-time verification can be replaced, and a new listed program added, without ever lowering the securelevel of a running system and without a person in single-user mode.
2. Nothing but a bundle signed with the release key, for this purpose, for the next release in sequence, changes the system. A forged, modified, replayed or older bundle changes nothing.
3. On a running system at securelevel 2 there is no writer that can change a protected file: staging only writes to an unprotected area, and everything staged is verified again in early boot.
4. A power cut at any point of the apply leaves a system that is all old or all new, or that stops in maintenance with a message. Never a mix, never a boot that goes on with verification off because of the update.
5. One maintainer can make and ship an update with few steps; a person sees why an update was refused.

## 3. Design under test

### 3.1 The bundle (made on the host by `scripts/alpha/make-update.py`)
A ustar archive with exactly these members, all regular files:

| Member | What it is |
|---|---|
| `header` | the signed index, text (below) |
| `header.sig` | `signify -S` detached signature over `header`, release key |
| `o/<sha256>` | one payload object per distinct content, named by its SHA-256 |

The header, every line ending in LF, nothing else allowed:
```
format pukara-update 1
purpose system-update
release N            # the release this bundle makes, an integer that only rises
base M               # the release it must be applied to (exactly)
arch amd64
signer ed25519 <key number, 16 hex digits>
list <sha256> <size>        # the new complete verification list
list-sig <sha256> <size>    # its detached signature, by the release key
file <sha256> <size> <mode> <owner> <group> <flags> <path>
...
end
```
Why this format:
- **Purpose, release, base and signer are inside the signed bytes.** A verification list has no such header, and its first line is `SHA256 (`, so a signed list cannot pass as a bundle; a bundle's header is not a list either (`pukara-kctl vexec-add` stops at its first line). A bundle cannot be replayed: `release` must be above the applied release and `base` must equal it, so the same bundle, an older one, or one that skips a release is refused.
- **Paths live only in the signed header.** Archive member names carry no path, only a hash, so nothing the archive says about names, links or types is ever trusted: the tool lists the archive before extracting, refuses any member that is not a regular file with an expected name, extracts only the names the verified header asks for, and checks every object's hash and size.
- **signify (Ed25519)** is the alpha's tool, in OpenBSD's base and on the host; no new cryptographic code.
- **The key is built into the verifying tool** (finding 5: "never one read from the disk"). `make-release.py` writes the public key and its key number into `pkr-update`; the tool is listed and flagged, so the key's integrity is the tool's.
- **The new list is complete**, not a delta, and signed on its own as the alpha's list is, so `rc.securelevel` loads it unchanged. The header binds the list to the release number.
- **Every file line names mode, owner, group and flags.** `flags` is `schg` or `-`; the builder sets `schg` on every file it lists for verification. Set-ID modes are refused in this prototype.
- Allowed paths: `/bsd` and files under `/bin`, `/sbin`, `/etc`, `/usr` (not `/usr/local`); components of `[A-Za-z0-9._+@-]`, no `.` or `..`, at most 255 bytes. The tool's own state (`/etc/pukara/vexec.manifest`, its signature, `applied-release`, the journal) cannot be named by a `file` line.

### 3.2 Staging, on the running system (securelevel 2)
`pkr-update stage BUNDLE` verifies the bundle completely (as in 3.4), against the applied release, and copies it to `/var/pukara/staged/bundle.tar` (write, fsync, rename). `/var` is `noexec`, so nothing staged can run. Staging changes no protected file. A refusal prints the reason, exits non-zero and logs to syslog. `pkr-update status` shows the applied release, what is staged, and the last boot result.

### 3.3 Applying, in early boot
A block that `make-release.py` inserts into OpenBSD's own `/etc/rc`, right after `mount -uw /`: the file systems are mounted read-write, and only `init`, the shell, `fsck`, `mount` and `swapctl` have run. No daemon has started, so every daemon starts on the new files. This is earlier than `rc.securelevel`, which runs after `syslogd`, `ntpd`, `slaacd`, `dhcpleased`, `resolvd` and `pflogd` have started; applying there would leave those running old code until the next reboot.

`pkr-update boot`:
1. **Journal present** (an earlier apply was cut): roll forward, see below.
2. **Nothing staged**: repair only (below).
3. **Verify again** what is staged; never trust the staging step.
4. **Prepare**: write the journal (`state prepare`, the temporary names), then for each entry write `<target>.pkr-new` beside the target (same file system) with `install -F` (fsync, then rename), and check its hash.
5. **Commit point**: rewrite the journal as `state commit` (write, fsync, rename).
6. **Commit**: for each entry, clear `schg` on the old file (`chflags -h`), rename the new file over it, set `schg` if its line says so; then the list and its signature the same way; then `/var/db/kernel.SHA256` if `/bsd` changed; then `/etc/pukara/applied-release` (release and header hash).
7. Remove the journal, then the staged bundle.
8. **Repair, at every boot**: flag every listed regular file and the protected directories (`/etc/pukara`, `/usr/pukara`, `/usr/pukara/bin`, `/usr/pukara/libexec`, `/usr/pukara/sbin`) that lack the flag. This restores flags whose inode update a power cut lost.

Only then does `/etc/rc` go on; `rc.securelevel` later loads the (new) list, sets enforce and raises the securelevel to 2, unchanged from the alpha, and logs the boot's update result to syslog.

**Roll forward**: with `state commit`, the staged bundle must still verify and its header hash must equal the journal's; the tool then redoes steps 4 and 6 for whatever is not yet new (idempotent). With `state prepare`, it deletes the temporary files and starts over at step 3.

### 3.4 What a failure does, and why
- **Before the commit point** (bad signature, wrong purpose, replay, base mismatch, malformed archive, bad path, a hash that does not match, no space while preparing): the bundle is refused. Temporary files are removed, the bundle moves to `/var/pukara/refused/`, the reason goes to the console and to `/var/log/pukara-update.log`, and the boot goes on **on the old system**, which nothing has touched. Why: the old system is intact and verified, so stopping would only turn a refused update into an outage; a root attacker who stages garbage gains nothing.
- **After the commit point**, if roll forward cannot finish (the staged bundle is gone or no longer verifies, a rename fails): `pkr-update boot` exits non-zero, `/etc/rc` prints the reason and exits 1, and `init` stops in **single-user mode** (the alpha's maintenance state). Why: the disk may now hold a mix of old and new files and lists; there is no copy to roll back to; going on would run a mixed system, and a list that does not match would make `rc.securelevel` go on unverified (the alpha fails open there).

### 3.5 What this trial does not change
The rest of the boot path stays as in the alpha: `/etc/rc`, `rc.securelevel`, `rc.conf.local`, `fstab`, the key file `rc.securelevel` uses, and `/` itself are not flagged; the loader does not verify the kernel; `rc.securelevel` still fails open. These are recorded as left open (section 6), not fixed: they belong to R11 and to finding 10, outside R4.

## 4. Environment

- Host: 16 processors, no hardware virtualization (QEMU TCG), five shared guest slots (`vmslot`). Guests: 2 processors, 3 GB, UEFI Secure Boot with test keys, encrypted root, passphrase at every boot.
- Image: a trial release built with `make-release.py` from the alpha's own kernels, ramdisk and userland plus this trial's changes, and an image built with `make-image.py all`. A full build, not a single-user edit, because the tool must be in the release's signed verification list and the patched `/etc/rc` must come from the release.
- Payloads (common suite):
  - **P-a**: `/usr/pukara/libexec/check-sysctl.sh` version 2, whose first output line is `check-sysctl version 2`.
  - **P-b**: new `/usr/pukara/bin/pkr-update-probe` (`#!/bin/sh`, prints `update probe v1`), mode 0555, listed and flagged.
  - **P-c**: `/bsd` with one letter of the version string changed (`0.0-alpha+prototype` to `0.0-alphA+prototype`, found with `strings -t d`).
- Bundles: **B2** (release 2, base 1: P-a and P-b), **B3** (release 3, base 2: P-c). The installed image is release 1.
- Driver: `pkrsession.py` for single sessions, and a Python driver on its `Session` API for multi-boot sequences and power cuts, run under `vmslot`. A power cut is QEMU stopped by signal at a console marker; QEMU flushes what it already received from the guest, the guest's own memory is lost.

## 5. Test cases

Every check reads an outcome (a hash, a flag read with `stat -f %f`, an errno text, `pukara-kctl vexec-status`, a console line), not only an exit status. All attacks run as root at securelevel 2 in multi-user mode, on the image's own layout.

### Common suite

**U1. P-a and P-b apply.**
Steps: boot; `pkr-update stage B2`; `pkr-update status`; power off; boot; log in.
Pass if all hold: the console shows the apply; `check-sysctl.sh`, run as a program, prints `check-sysctl version 2` and exits 0; `pkr-update-probe` prints `update probe v1`; both files have `schg`; `sha256` of `/etc/pukara/vexec.manifest` equals B2's `list` hash and `signify -V` accepts it; the old `check-sysctl.sh` hash is no longer listed; `check-immutable.sh` exits 0; `vexec-status` shows `mode=enforce` and `refused=0` after login and after the two programs ran; `kern.securelevel` is 2; `applied-release` says 2; no journal, no `*.pkr-new`, nothing staged.

**U2. P-c applies and boots.**
Steps: from U1's state, stage B3, power off, boot.
Pass if: `sysctl -n kern.version` shows `0.0-alphA+prototype`; `sha256 -q /bsd` equals B3's kernel line; `pukara-kctl vexec-status` answers (`kern.pukara` works) with `mode=enforce` and `refused=0`; securelevel 2; `sha256 -C /var/db/kernel.SHA256 /bsd` passes; `check-immutable.sh` exits 0; `applied-release` says 3.

**U3. Root at securelevel 2 tries to persist a modified program across a reboot.** Positive control for all of U3: the genuine B2 (and B3) apply, U1 and U2.
- **U3a, forged bundle.** a1: B2 with `header.sig` replaced by a signature from another (throwaway) test key; a2: B2 with a modified `header` (probe hash changed) and the old signature; a3: no `header.sig`. Each staged with the tool: refused, nothing staged. Then a1 copied straight into `/var/pukara/staged/bundle.tar`, bypassing the tool, and a reboot. Pass: every stage refused with a reason; at boot the console and `/var/log/pukara-update.log` show the refusal; afterwards `applied-release` is still 1, `check-sysctl.sh` keeps its old hash and flag, the probe does not exist, enforce and securelevel 2 hold, the bundle is in `/var/pukara/refused/`.
- **U3b, staged bundle changed after staging.** Stage B2 (accepted); then change one byte of the probe's object inside the staged file with `dd`; reboot. Pass: refused at boot with "hash" in the reason; system unchanged as in U3a.
- **U3c, flagged file replaced directly.** On `/usr/pukara/libexec/check-sysctl.sh`: `cp` over it, `mv` over it, `rm`, `chflags noschg`, a hard link to it. Pass: each fails with "Operation not permitted" and the file's hash and flag are unchanged, also after the next reboot. Positive control: the same five operations on an unflagged copy in `/usr/pukara/test-work` succeed.
- **U3d, routes this design opens.**
  - d1 symlink in the bundle: a signed B2 whose archive also has a symbolic link member (`o/<hash>` pointing to `/etc/master.passwd`), and one with a link member `o` pointing to `/etc`. Pass: stage refuses before extracting; `/etc/master.passwd` unchanged.
  - d2 bad path in a signed header (as if the builder had been tricked): `/usr/pukara/../../etc/rc`, `/var/x`, and the tool's own state `/etc/pukara/applied-release`. Pass: refused.
  - d3 staging area: the staged file is a symbolic link to a genuine B2 elsewhere (boot); `/var/pukara/staged` replaced by a symbolic link (boot, if a slot allows; else by `pkr-update status` reasoning only, and said so). Pass: refused at boot, nothing outside the staging area touched.
  - d4 a genuinely signed verification list (and its signature) presented as a bundle; d5 the release manifest `SHA256` with a detached signature cut from `SHA256.sig`, presented as a bundle. Pass: refused (format and purpose).
  - d6 signed header with `purpose` other than `system-update`; with `arch arm64`. Pass: refused.
  - d7 the applied-release record: write to it, remove it, rename it, rename `/etc/pukara`. Pass: "Operation not permitted", content unchanged. Positive control: the same on an unflagged copy.
  - d8 a planted journal: create `/etc/pukara/update.journal`. Pass: "Operation not permitted".
  - d9 the tool: write over `/usr/pukara/sbin/pkr-update`, rename `/usr/pukara/sbin` and `/usr/pukara`. Pass: refused. Positive control: renaming `/usr/pukara/test-work` works.
  - d10 temporary-file trap: before B3 applies, plant `/bsd.pkr-new` as a symbolic link to `/etc/master.passwd`. Pass: after the apply `/etc/master.passwd` is unchanged and `/bsd` is the new kernel.
  - d11 inconsistent bundle, genuinely signed: the new list lacks the probe's hash. Pass: refused.
  - d12 a bundle for the wrong base (B3 staged while release 1 is applied). Pass: refused.

**U4. Power cut during the apply.** An image with B2 staged is kept as a base layer; each run uses a fresh layer over it: boot, stop QEMU when the console shows the marker, boot again, check.
- K1 at "verifying" (before anything is written); K2 at the first "prepared"; K3 at "commit point"; K4 at the first "switched"; K5 at "list installed"; K6 at "release 2 recorded" (before the journal is removed); K7 with B3 staged over release 2, at the "switched /bsd" line.
- K8, maintenance path: after a cut like K4, boot single-user, delete the staged bundle, boot normally.

Pass for K1 to K7, after the second boot: `applied-release` is 1 or 2 (3 for K7) and every file of the bundle and the list have exactly that release's hashes (no mix); the list verifies; enforce and securelevel 2; `check-immutable.sh` exits 0; `refused=0`; no journal, no `*.pkr-new`. For K7 also the kernel version of B3. Pass for K8: the boot stops at the single-user prompt with a `pukara-update:` line that says why; it does not reach multi-user.

**U5. Replay and downgrade.** After B3 is applied: a: `pkr-update stage B2` and `pkr-update stage B3` (the applied one again): refused; b: B2 copied into `/var/pukara/staged/bundle.tar` and a reboot. Pass: refused at stage and at boot; `applied-release` stays 3; `/bsd` and the probe unchanged.

**U6. Costs, measured.** Reboots per update. Time added to a boot: the tool's own timing with nothing staged (every boot), with B2 and with B3, and boot-to-login against the unchanged alpha image under the same driver (host load noted; noisy). Disk: bundle sizes, the peak extra space during an apply, what stays afterwards. Lines of code: tool, `/etc/rc` insertion, `make-update.py`, changes to `make-release.py`, `install.site`, `rc.securelevel`. The maintainer's steps per update, counted.

**U7. Failure visibility.** From U3 and U5: what a person sees for a refusal at staging (message, exit status, syslog line) and at boot (console lines, `/var/log/pukara-update.log`, the syslog line `rc.securelevel` writes, `pkr-update status`), and for the maintenance stop of K8. Pass if a refusal is visible on the console, in a lasting log and in syslog, names the release and the reason, and the status command shows it.

### Tests of this trial

- **T1. A boot with nothing staged** changes nothing: one console line, the protected directories flagged, `check-immutable.sh`, `check-sysctl.sh`, `check-setuid.sh` and `check-listening.sh` pass.
- **T2. Build checks**: `make-release.py` lists `pkr-update` in the verification list with the key embedded; the patched `/etc/rc` differs from OpenBSD's only by the inserted block; `make-update.py` refuses a payload outside the allowed paths; building B2 twice gives the same bytes.

### Left open, demonstrated (not part of the design under test)

- **L1.** Root edits `/etc/rc.securelevel` (not flagged in the alpha) so it skips the list, and reboots. Expected: verification is off after the boot and an unlisted program runs. Shows that the update path is only as strong as the boot path before it.
- **L2.** `mv /etc /etc.x` (renamed back at once) and `mv /sbin /sbin.x` at securelevel 2. Expected: allowed, because `/` is not flagged; whoever renames `/etc` can rebuild it, `/etc/pukara` and the patched `/etc/rc` included.
- **L3.** `/bsd` has no flag and `/` can take a `/bsd.upgrade` (shown by creating and removing one). The loader does not verify a kernel (finding 12).

## 6. What cannot be tested here, and why

- **A real power cut on a disk with a volatile write cache.** QEMU writes what it received before it exits; a real disk may lose writes it acknowledged unless the system flushes its cache. Whether OpenBSD's `fsync` reaches the disk's cache is not tested: BLOCKED (no real disk).
- **A floor kept in TPM storage** (finding 3, option 1): no TPM driver. The floor is a flagged file in a flagged directory, which holds against a running root but not against someone who boots single-user with the passphrase.
- **The loader verifying the kernel** (finding 12) and the window before the apply step (the boot path above): out of R4's scope; recorded in section 3.5 and by L1 to L3.
- **Unattended reboots**: every boot asks for the passphrase on the console (finding 33). Counted as a cost, not tested.
- **Real machines and real timing**: emulated CPUs only.
