# R4 option 3, "Flags on a subset only": test plan

Trial `r4-subset`, branch `trial/r4-subset`, from the alpha commit `d48e75f`
(a rollback: nothing from option 2's trial `r4-ab` is in it). Written
before the implementation. The facts in section 3 come from the 8.0
sources and from exploration X1 of trial `r4-ab`, which ran on the same
alpha image.

## 1. The option, in the audits' words

Third audit, R4 option 3: "**Flags on a subset only.** For: fewer reboots.
Against: a running root can replace files."

Second audit, finding 5, option 3: "**Flags on a defined subset only;
load-time verification covers the rest.** For: fewer reboots. Against: a
running root can replace files, and only the hash check stands between
that and execution."

The problem (finding 5): at securelevel above 0 nobody can clear `schg`,
and at 2 no disk opens for writing, so "on a running system a base file
cannot be replaced".

## 2. What the option must achieve

The common suite (U1 to U7, same IDs as the other R4 trials): P-a and P-b
apply and run under `enforce` at securelevel 2 after the update, with
the list matching, `check-immutable.sh` passing and no refusals (U1); P-c,
a kernel differing in one letter of its version string, applies and boots
(U2); a root attacker at securelevel 2 cannot persist a modified program
by the option's own route (U3); a power cut leaves the old or the new
release, or a clean stop, never a mix and never verification off (U4); a
downgrade is refused, or the option says it cannot tell (U5); costs (U6);
what a person sees when an update is refused (U7).

## 3. Facts the design rests on

- **vexec runs a program only if** its SHA-256 is in the kernel's table,
  the file is immutable (`schg`, or on a file system mounted read-only),
  and nobody has it open for writing; otherwise "not listed" or "not
  immutable". The table is loaded once at boot and is fixed once the mode
  is raised. It holds hashes, not paths: listed content runs under any
  name (X1). A script run as `sh FILE` is not checked; the alpha's boot
  test runs its gates that way (`boot-test.py`, `gate_step`).
- **Nothing is checked before the list is loaded** (mode `off` until
  `rc.securelevel` loads it): everything `rc` runs before that, and the
  list loader itself (`pukara-kctl`, `signify`), runs unchecked at
  securelevel 0.
- At securelevel 2: `schg` cannot be cleared; files without it can get it;
  a directory holding flagged files can be renamed unless it is flagged
  itself; raw disks are closed; `mount -uw` of a read-only file system is
  allowed (X1, F2 and F3).
- In the alpha, `/bsd`, `/etc/rc`, `/etc/rc.securelevel` and
  `/etc/pukara/vexec.mode` are not flagged (X1).

## 4. The design under test

**Which subset, and why.** "Load-time verification covers the rest" can
only mean the files that do not run before the list is loaded: a file the
boot runs before that is not checked at all, so if root could replace it,
the next boot would run root's code at securelevel 0. And "the rest" must
still be immutable, or vexec refuses it ("not immutable"). So:

- **Flagged (the subset, `schg`):** every listed base file (as the alpha),
  and the boot chain the alpha leaves open: `/bsd`, `/etc/rc`,
  `/etc/rc.securelevel`, `/etc/signify/*`, `/etc/pukara/vexec.mode`, the
  directories `/etc/pukara` and `/etc/signify`, and the list loader, moved
  from `/usr/pukara/bin/pukara-kctl` to `/sbin/pukara-kctl` because
  `/usr/pukara` becomes the updatable part. The updater, `/sbin/pkr-site`,
  is flagged too.
- **Not flagged, updatable while the system runs ("the rest"):** the
  project's own site tree, `/usr/pukara` (`bin/`, `libexec/`: the gate
  scripts and tools, which run only after the list is loaded), and the
  list itself, which has to change with them. These live on their own file
  system, partition `j` (was `/usr/src`), mounted read-only, so vexec
  accepts them as immutable.

The reverse subset (base files unflagged, site files flagged) is rejected
without a test: base holds what `rc` runs before the list is loaded.
The literal reading (unflagged files on a read-write file system) is test
O3-RW.

**Layout of `/usr/pukara`** (file system `j`, `ro,nodev,nosuid`):
`site/N/` holds site release N (`bin/`, `libexec/`, `vexec.manifest`,
`vexec.manifest.sig`, `release`); `site/current` is a symbolic link to `N`;
`bin` and `libexec` are links to `site/current/bin` and
`site/current/libexec`. `/etc/pukara/vexec.manifest`, its `.sig` and
`/etc/pukara/release` are flagged links into `site/current/`. One
`rename` of `site/current` switches programs and list together.

**Update flow:** `pkr-site apply BUNDLE` at securelevel 2: verify the
bundle's signed manifest (`signify -e`, release key from the flagged
`/etc/signify`, object `site-release`, sequence N); refuse N not above the
current release; check every file's hash; refuse paths outside
`/usr/pukara` and the list; `mount -uw /usr/pukara`; build `site/N` from
`site/current` plus the bundle; switch `site/current` with one `rename`;
`mount -ur /usr/pukara`. Changed programs run after the next ordinary
reboot, because the kernel's table is fixed until then; other files take
effect at once.

**Kernel and base:** outside the updatable part, so this option has no
path for them. P-c is expected to be impossible by option 3 (U2).

**Changes to the alpha:** `pukara-kctl` moved to `/sbin` (and
`rc.securelevel` changed to match, with a link left at the old path);
the boot chain flagged; `check-immutable.sh` counts a file on a read-only
mount as immutable, as vexec does. Conversion (`pkr-site convert`, once,
in single-user mode) makes the layout from the installed image.

## 5. Environment

The trial's own image (qcow2 layer over the shared alpha image), test
keys only, guests under `vmslot`. Payloads as in `r4-ab`: P-a
`check-sysctl.sh.v2` (SHA-256 `37d767be…`), P-b `pkr-update-probe`
(`bd1dd83d…`), P-c `bsd.pc` (`044f4176…`), attacker script `evil.sh`
(`00837b0d…`).

## 6. Tests

| ID | What | Pass |
|----|------|------|
| A1 | Conversion: boot after `pkr-site convert` | `enforce`, securelevel 2, `check-immutable.sh` passes, refused 0, `/usr/pukara` read-only |
| O3-RW | The literal reading: P-a unflagged on a read-write `/usr`, then replaced in place at securelevel 2 | records what vexec does (expected: "not immutable") |
| U1 | Bundle 1 (P-a v2, P-b) applied at securelevel 2; run before and after one ordinary reboot | after the reboot both run, list verifies, `check-immutable.sh` passes, refused 0 |
| U2 | P-c | applies and boots (expected: impossible by this option; recorded with the refusals) |
| U3 | Root at securelevel 2 by the option's own route (`mount -uw /usr/pukara`): a) P-a replaced by the attacker's script; b) `check-immutable.sh` replaced by one that reports success; c) a listed program (`/bin/ksh`) copied over P-a; d) the flagged boot chain; then a reboot. Positive control: a genuine bundle applies | no attacker code runs after the reboot |
| U4 | Power cuts: c1 while `site/N` is built; c2 just after the switch, before the read-only remount; c3 during the first reboot after an apply | each next boot is all old or all new with the list enforced |
| U5 | Bundle 0 (older genuine release) applied; root points `site/current` back at an older site release | refused, or the option says it cannot tell |
| U6 | Costs | reboots per update, boot time added, disk, lines of code, maintainer steps |
| U7 | Bundle signed with another key; bundle with a file changed after signing | refused with a clear message, nothing changed |

## 7. Positive controls

A1 before the tests; U3's genuine bundle; in U4 the final boot checks that
a later genuine apply still works.

## 8. What cannot be tested here

Real firmware and hardware timing; anything about the kernel path beyond
showing it is not covered.
