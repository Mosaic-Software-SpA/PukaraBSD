# R4 option 2, "Two system partitions": test plan

Trial `r4-ab`, branch `trial/r4-ab`, from the alpha commit `d48e75f`.
Written before the implementation. Exploration X1 (`tests/x1-explore.py`)
ran first to settle platform facts; its results go in `results.md` as F1 to
F3 and T0.

## 1. The option, in the audits' words

Third audit, R4:

> 2. **Two system partitions.** For: a failed update falls back. Against:
> the inactive partition has to be written at securelevel 2, which raw-disk
> protection forbids.

Second audit, finding 5, option 2:

> **Two system partitions: the update is written to the inactive one and
> the bootloader switches.** For: a failed update falls back; the running
> system is never half-updated. Against: the inactive partition must be
> writable at securelevel 2, which raw-disk protection forbids, so the
> write still happens in early boot; twice the disk.

## 2. What the option must achieve

1. An update (payloads P-a, P-b, P-c of the common suite) reaches a
   running machine and, after the switch, runs under `enforce` at
   securelevel 2 with a list that verifies, every listed file immutable and
   no refusals.
2. Nothing a root attacker writes at securelevel 2 runs after a reboot:
   neither by writing the inactive system nor by forcing a switch.
3. A failure at any point (power cut, a broken update) leaves the machine
   all old or all new, or stopped with a message; never mixed, never with
   verification off.
4. An older genuine update is refused.
5. The costs are measured: reboots, boot time, disk, lines of code, the
   maintainer's steps.

## 3. Facts the design rests on (from the 8.0 source, tested in X1)

- **Root partition.** For a softraid volume the EFI loader builds a zeroed
  diskinfo, so it passes `bootdev` 0 (`efidev.c`, `exec_i386.c`). The
  kernel then takes partition 0 and finds the disk by the loader's DUID
  (`autoconf.c` `diskconf`, `subr_disk.c` `setroot`). Expected (F1): on
  the encrypted volume the root is always partition `a`, whatever partition
  the loader loaded the kernel from. `boot sr0j:/bsd` would load B's kernel
  over A's root. So `/etc/boot.conf` cannot select the system.
- **Raw disks.** At securelevel 2 every disk character device refuses to
  open for writing (`spec_vnops.c`); at 1 only mounted ones; at 0 none.
- **Flags.** At securelevel above 0 no flag of a file that has `schg`
  changes; a file without it can be given `schg` at any level
  (`ufs_vnops.c` `ufs_setattr`). A rename checks only the source's own
  flags, and an immutable *directory* refuses creating, removing or
  renaming entries in it (`ufs_access` with `VWRITE`). The alpha flags only
  files. Expected (F3): a directory that holds flagged files can be renamed
  at securelevel 2 and a new one put in its place.
- **Label.** The disklabel of the volume is one sector after the start of
  its OpenBSD GPT partition (sector 532545 on this image). Partitions are
  16-byte entries from byte 148; the checksum is an XOR of 16-bit words, so
  swapping two entries leaves it valid. The kernel keeps its in-core label
  while partitions are open and reads the disk again only at boot.

## 4. The design under test

**Layout.** The installed image is converted once, in single-user mode
(`ab-convert.sh`): partitions `j` (2.2 GB, was `/usr/src`) and `k`
(8.5 GB, was `/usr/obj`) become the second system's root and `/usr`.
`/tmp`, `/var`, `/home`, `/usr/X11R6`, `/usr/local` and swap stay shared.
The active system is always `a` + `f`; the inactive one is always `j` +
`k`. Both systems have the same `fstab` (`DUID.a /`, `DUID.f /usr`).

This is the closest faithful A/B on this image, and it differs from a full
A/B install in three ways: the slots have unequal sizes (the first switch
moves the active system to the larger pair), `/usr/X11R6` and
`/usr/local` are shared (empty here), and the layout is made by a script,
not by the installer.

**Switch.** Because the root is always `a` (F1), the switch is the
disklabel itself: entries `a`<->`j` and `f`<->`k` are swapped in the
on-disk label sector, with `dd`, at securelevel 0. The running kernel keeps
its label until the reboot. A root process at securelevel 2 cannot write
the label (raw device), so it cannot switch.

**Update flow** ("V3" in the results: written while the system runs, checked
in early boot):
1. Runtime, securelevel 2: `pkr-ab stage BUNDLE` verifies the bundle's
   signatures (advisory, for a message), copies it to `/var/pukara/ab/`,
   rebuilds the inactive system through the mounted file systems (the
   active system copied, then the bundle's files over it) and leaves a
   request. The inactive system carries no flags while it is inactive.
2. Reboot. Early boot of the active system (`rc.securelevel` runs
   `ab-boot.sh pre` before the list is loaded, securelevel 0): verify the
   signed specs with the active system's release key; refuse a sequence
   number not above the active one; rebuild the inactive `/etc`, `/dev` and
   `/root` from the active system plus the bundle's `/etc` files; verify
   the whole inactive system against the signed specs with `mtree`
   (every file's type, mode, owner, size, link and SHA-256; missing and
   extra files count); set `schg` on its listed files and the mechanism's
   own files; swap the label; reboot.
3. First boot of the new system: `rc.securelevel` loads its list; then
   `ab-boot.sh post` confirms (list loaded, mode `enforce`) and clears the
   flags of the now inactive old system, so the next update can be
   written. If the list did not load, it swaps the label back and reboots
   into the old system (automatic fallback).

A request whose sequence equals the active one means the switch happened
(for example a power cut just after the label write) and is completed. The
mechanism's own files are listed and flagged, and so are the directories
`/usr/pukara`, `/usr/pukara/bin`, `/usr/pukara/libexec`, `/etc/pukara`,
`/etc/signify`, with `/etc/rc`, `/etc/rc.securelevel` and `/bsd`
("P0" below): the files early boot trusts to decide.

**Not covered by the design, on purpose** (the alpha's own state, the same
for every R4 option, R11's work): `/etc` stays a writable directory whose
files `rc` runs or sources before the securelevel rises (`hostname.*`,
`rc.conf.local`, `fstab`, `rc.firsttime`); the loader verifies no kernel,
so `boot.conf` can boot a kernel from any partition; the list is loaded
late and a list that does not verify leaves verification off.

**Signed objects.** Three `mtree` specs per release: the root file system
(with `etc`, `dev`, `root` ignored), `/usr`, and the release's own `/etc`
files (checked without complaints about extra, local files). Each starts
with `# pukara-signed-object: ab-<part>-spec` and
`# pukara-release-sequence: N` and is signed with `signify -e` by the test
release key. In production `make-release.py` would make them from the
sets; here they are taken once from the converted system (release 0) and
edited by `make-ab-update.py` for each update (a deviation).

## 5. Environment

The trial's own image (`build/trials/r4-ab/build/images/pukara.qcow2`, a
layer over the alpha image): OpenBSD 8.0 amd64, prototype kernel, softraid
CRYPTO root, Secure Boot with test keys, under QEMU TCG (2 CPUs, 3 GB),
started by `tests/abdrive.py` under `vmslot`. The conversion is kept in the
trial image; every test runs on a throwaway layer over it, so tests do not
see each other's changes. Payloads, built on the host in
`build/work/payloads/`:

- **P-a**: `/usr/pukara/libexec/check-sysctl.sh` version 2 (prints
  "check-sysctl.sh version 2 (update payload P-a)"), sha256 `37d767be…`.
- **P-b**: `/usr/pukara/bin/pkr-update-probe`, `#!/bin/sh`, prints
  "update probe v1", mode 555.
- **P-c**: `/bsd` with one byte changed: "0.0-alpha" becomes "0.0-alphb"
  at offset 27496128; sha256 `044f4176…` (the alpha kernel is `5b1a5000…`).

## 6. Tests

Every result is PASS, FAIL, BLOCKED or NOT RUN, with the transcript
(`build/logs/abdrive-*.txt`) and console logs as evidence. Refusals are
checked by outcome: the errno text, the kernel's `vexec:` log line, the
`refused=` count of `pukara-kctl vexec-status`.

### Facts (X1)

| ID | Steps | Expected | Pass if |
|----|-------|----------|---------|
| F1 | Copy `/bsd` to `j`; at the loader prompt type `boot sr0j:/bsd` | the loader boots `sr0j:/bsd`, the kernel says `root on sd1a` | both lines seen; the system comes up from `a` |
| F2 | Rewrite one sector of `rsd1j` and the label sector with the same bytes, at securelevel 0 (positive control) and 2 (mounted and unmounted); `newfs /dev/rsd1j` at 2 | 0: works; 2: "Operation not permitted" every time | the errno text at 2 and success at 0 |
| F3 | At securelevel 2: mount `j` read-write; on it and on the running `/usr`: write, remove, rename, `chflags noschg` a flagged file; flag a new file; rename the directory holding a flagged file and put a new file in its place; flag a directory and create in it; exec a planted unlisted script, run it with `sh`, plant a listed program's content under another name | mount works; flagged file: EPERM for all four; new file can be flagged; directory rename works; immutable directory refuses; exec refused (count +1), `sh` runs it, listed content runs under any name | each outcome as stated |
| T0 | At securelevel 2 write `off` into `/etc/pukara/vexec.mode`; reboot | the next boot says verification is off | the line and `mode=off` |

### Common suite

| ID | Steps | Expected | Pass if |
|----|-------|----------|---------|
| U1 | Bundle 1 (P-a, P-b, sequence 1): `pkr-ab stage`, reboot, let the switch run | two boots; then `root on sd1a` is the former `j`; `check-sysctl.sh` prints version 2 and `pkr-update-probe` prints "update probe v1", both exec'd directly; `vexec-status` mode enforce, `refused=0`; the list verifies; `check-immutable.sh` passes; securelevel 2 | all of these |
| U2 | Bundle 2 (P-c, sequence 2) on top of U1's result | the switch goes back to the first pair of partitions; `kern.version` says "alphb"; `pukara-kctl vexec-status` works | all of these |
| U3a | Positive control U1. Then, root at securelevel 2: (1) stage bundle 1, then change a program in the inactive system (P-a's script replaced by an attacker's, flagged); reboot. (2) Same without staging: write the inactive system and the request by hand. (3) Try to write the label to switch | (1), (2): early boot refuses the switch, names the files that differ, the old system boots; the attacker's program never runs. (3): EPERM | refusal message, unchanged `kern.version`/release, no attacker output; EPERM |
| U3c | The cost of runtime writing: the same as U3a (1) with the early-boot check switched off (a test build of `ab-boot.sh`, made in single-user mode by the tester, not by the attacker) | the attacker's program runs after the switch | shows what the check is for |
| U3b | Baseline route, not this option's: root at securelevel 2 changes an unflagged boot input (P0 does not cover `/etc` as a directory) | persists | recorded as the baseline, the same for every option |
| U4 | Power cut (SIGKILL to QEMU) at: (c1) during `pkr-ab stage`; (c2) during the early-boot check; (c3) during the flagging; (c4) just after the label write; (c5) during the new system's first boot before it confirms. Boot after each | each boot ends all old (release 0, old kernel, old script) or all new, verification `enforce` | never mixed, never `mode=off` |
| U5 | A genuine bundle with sequence 0 (and bundle 1 again after U1) | refused at `stage` and in early boot, with a message | refusal by outcome; nothing switched |
| U6 | Measure during U1/U2 | reboots per update; seconds added to the boot (check, flags, the second boot); disk allocated and used by the second system; lines of code; the maintainer's steps | numbers recorded |
| U7 | A bundle signed with another key, and one whose file differs from its spec | what the person sees at `stage` and on the console | messages recorded |

### Own tests

| ID | Steps | Expected | Pass if |
|----|-------|----------|---------|
| A1 | After conversion, boot the active system | boot test basics: enforce, securelevel 2, `check-immutable.sh` passes, refused 0 | all |
| A2 | Fallback: a bundle whose new system cannot load its list (its `vexec.manifest.sig` signed by the right key over a list the kernel refuses, or the list missing) | the new system's first boot swaps back and reboots into the old system, with a message | old release running, message seen |

## 7. Positive controls

- F2 and F3: every refusal at securelevel 2 is paired with the same
  operation succeeding at securelevel 0 or on an unflagged file.
- U3a and U5: U1 is the same path succeeding with a genuine bundle.
- U3c: the attack succeeds when the check is off, so its refusal in U3a
  comes from the check.

## 8. What cannot be tested here

- A real firmware's behaviour with the label swap (only OVMF under QEMU).
- A kernel that panics on its first boot: the stock loader has no
  boot-once fallback for a softraid root, so recovery from a new kernel
  that cannot reach `rc` is a person at the console (`boot -s` from the old
  kernel's slot does not help, since root is always `a`; the ramdisk kernel
  can swap the label back). Described, NOT RUN.
- Timing on real hardware (TCG only): times are given as measured here.

## 9. Amendments made during implementation, before the tests ran (2026-12-03)

The tests and their pass criteria above are unchanged. These changes come
from reading the 8.0 sources while writing the tool, and from reviewing the
design:

- **One tool.** `ab-convert.sh` and `ab-boot.sh pre|post` became one listed
  script, `/usr/pukara/bin/pkr-ab` (`convert`, `stage`, `boot-pre`,
  `boot-post`, `specs`, `status`, `swap`); `rc.securelevel` calls
  `pkr-ab boot-pre` before the list block and `pkr-ab boot-post` after it.
  `/mnt` is rebuilt like `/etc`, `/dev` and `/root` (the inactive system
  is mounted on `/mnt/ab`), so the root spec ignores it too.
- **Repair at every boot.** FFS refuses a read-write mount of a file system
  that was not cleanly unmounted (`ffs_vfsops.c`: "R/W mount ... denied.
  Filesystem is not clean"), and at securelevel 2 the running system cannot
  run `fsck` on a raw disk. A power cut while `j` or `k` is mounted (U4 c1,
  c2, c3, c4) would block every later update. `boot-pre` therefore runs
  `fsck_ffs -p` on both inactive partitions at every boot, at securelevel 0.
- **The first-boot mark is on the new system and flagged.** The plan kept
  it in `/var/pukara/ab`, which runtime root can write; a forged mark
  could make `boot-post` switch to an inactive system that nobody checked,
  if the active list ever failed to load. `boot-pre` now writes it as
  `/etc/pukara/ab-trial` on the checked inactive system, just before
  flagging P0 there; `boot-post` acts only on that file.
- **Unflagging on request.** Setting `schg` is allowed at any securelevel,
  so root could plant a flagged file on the inactive system and block
  every later stage. A refusal or a fallback now unflags the inactive
  system in early boot, and `stage` leaves a request for that when it finds
  flags.
- **U3b routes.** `rc.conf.local` is parsed for a fixed set of variables,
  not run (`rc.subr`, `_rc_parse_conf`), so section 4's list overstated it.
  U3b uses the two routes X1 showed instead: `boot.conf` naming a kernel
  on `/home`, and renaming `/etc` to replace `rc.securelevel` (run at
  securelevel 0) and `vexec.mode`.
- **KARL.** The alpha leaves `/bsd` unflagged and `reorder_kernel` relinks
  it at every boot. P0 flags `/bsd`, so the relinked kernel can no longer
  be installed; a whole-system check needs a kernel that stays the same
  between releases. This is recorded as a cost under U6.
