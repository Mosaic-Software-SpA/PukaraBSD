# Results: installer option 3, OpenBSD's installer kept as the alpha has it, PukaraBSD's questions in a setup program at first boot

Trial `inst-firstboot`, branch `trial/inst-firstboot`. Test plan: commit `8ac32ac`, written before the implementation. Evidence paths are relative to `build/trials/inst-firstboot/` (git-ignored, kept on the machine); run stamps are the dates in the logs (2026-12-03, UTC). Option 2 (`trial/inst-asis`, `opt2-alpha-as-is/results.md`) is the baseline; the installer is the same in both, so where a result is the installer's, it is the same.

## What was implemented

| Commit | What |
|---|---|
| `a02906c` | `pukara-setup` (the setup program), its call in `rc.securelevel`, the `install.site` additions, `efivar.pl`, `make-image.py --answers --keep-prefirstboot` |
| `39f8aab` | two faults found by a dry run, fixed (below); test keys and answer files (`tests/make-answers.py`); option 2's drivers copied |
| `5d79b87` | drivers for T2's first boot, T6 and T7 |

Files and sizes (`git diff --stat d48e75f`): `site/usr/pukara/libexec/pukara-setup` 450 lines (new), `site/usr/pukara/libexec/efivar.pl` 73 (new, test hook only), `site/install.site` +64, `site/etc/rc.securelevel` +5, `make-image.py` +35/-2 (harness, not shipped). `install.sub`: the alpha's four lines, nothing more; `/etc/rc`: nothing. The release was remade with `make-release.py` from the alpha's kernels, ramdisk and userland programs (`build/work/make-release.log`): verification list 920 files (the alpha's 919 and `pukara-setup`), `site80.tgz` 2,744,548 bytes (30,720 more), `bsd.rd` unchanged (SHA-256 `ea78af06...`).

A dry run of the setup in a single-user session on the alpha image (securelevel 0, a throwaway layer; `build/work/dryrun-setup.log`, `dryrun-setup2.log`) found two faults before any install: OpenBSD's ksh has a built-in alias `stop='kill -STOP'`, so a function of that name was a syntax error ("syntax error: `(' unexpected"); and a key check read its argument after `set --` had replaced it. After the fixes the dry run did what the design says: an RSA administrator key refused with nothing changed; a good answer file applied, recorded and locked (`sshd -T` showing the new settings; `rm` of the marker: "Operation not permitted"); a second run printing only "pukara-setup: setup was done on 2026-12-03T05:57:34Z; it is locked."

## T8 costs
- OpenBSD files changed: none beyond the alpha's four lines of `install.sub`. Ramdisk: nothing added (295 KB free, as in option 2).
- Our files: 450 + 73 lines new, 69 lines added to the alpha's site files; the site set grows by 30,720 bytes.
- Release merge: the `install.sub` edit is the alpha's, which applies to current OpenBSD (option 2, T8). Option 3 depends on the order in `/etc/rc`: host keys made (line 571) before `sh /etc/rc.securelevel` (636), the default securelevel set after it (639), `sshd` started from the daemons list (672) and `rc.firsttime` run last (679). `etc/rc` of current OpenBSD (`openbsd-src` at `5da2b32c6c8`) is byte for byte the 8.0 file, so the order holds today; a change there would need the setup to follow it.

## Results per test

No further guest was run in the finishing session: T2, T6 and T7 already had console evidence. Logs are in `build/logs/`.

| Test | Result | Evidence |
|---|---|---|
| T1 unattended install, first boot | PASS | reported by the earlier session; `pukara-install.console.log`, `pukara-firstboot.console.log`; T6 boot 1 (`t6-opt3-boot1.console.log`) is the same flow, from an answer file on sd1, and finishes with "Setup is done" |
| T2 interactive, Enter only; setup screen | PASS | `t2-opt3-install.console.log` (install with Enter, reboot), `t2-opt3-firstboot.console.log` lines 140-181 (the text below). With Enter only, the safe default `stop` halts the boot on an unencrypted disk, changes nothing and leaves setup to run again: this is the designed behaviour |
| T3 tampered set refused | NOT RUN (no verdict) | `t3-opt3-installer.console.log` ends at `boot>`; `t3-opt3-b-installer.console.log` reaches the installer shell and reboots, with no refusal line. Same installer as option 2, whose T3 result stands for it |
| T4/T5 answers reach the system, side effects | PASS (partial) | `session-t45-opt3-20261203T104018Z.out`: `PermitRootLogin prohibit-password`, `PasswordAuthentication no`; T6 boot 1 lists the files written and locked. One line `fw_update: failed.` (no network in the guest; expected) |
| T6 once, at securelevel 0, locked after | PASS | boot 1: log header `kern.securelevel=0`; test hook wrote EFI variable at securelevel 0 ("2026-12-03T10:43:59Z securelevel 0"); after boot `sysctl kern.securelevel` = 2, the same hook from multi-user: `EPERM`; `/etc/pukara/setup` and its files `schg`. Boot 2 (`t6-opt3-boot2.console.log`): "setup was done on 2026-12-03T10:43:59Z; it is locked.", one setup record in the log, securelevel 2 |
| T7 verification stops on injected failure | PASS | `session-...-t7-opt3-inject-s.console.log`: `schg` removed from `/usr/bin/banner` in single user. `t7-opt3-boot1.console.log` lines 155-166: "FAILED listed programs present and immutable ... not immutable: /usr/bin/banner", then "PukaraBSD setup stops the boot: this system does not match its release (failed: check-immutable). Nothing was changed". `...-t7-opt3-after-s.console.log` confirms nothing was written |
| T8 costs | PASS | above |
| T9 upgrade path | BLOCKED | `t9-opt3-upgrade.console.log`: cd0 "Not Ready", "No filesystems found on cd0"; the harness did not attach the release medium |
| 600-second gate unattended | NOT RUN | |

## The first-boot screen (T2, Enter only, as captured)

```
--- PukaraBSD setup ----------
This machine was installed with OpenBSD's installer. PukaraBSD asks its
own questions here, once, before the system starts its services. Until
setup is done nothing is reachable from the network.
kern.securelevel=0 (setup runs before it rises); Thu Dec  3 04:39:32 CST 2026

--- Checking this system against its release ----------
  ok      immutable files: 920, all on the verification list
  ok      no file system is mounted wxallowed
  ok      /tmp, /home and /var are mounted noexec
  ok      /etc/signify holds only PukaraBSD's keys
  NOTE    the root file system is NOT encrypted (sd0)

--- Setup on the console ----------
Three questions follow, each with its explanation; Enter takes the default
shown in brackets, which is the safe choice. Without an answer here the
boot goes on after 600 seconds with everything off, and setup runs again
at the next boot.
Begin setup? [Enter]

--- The root disk is not encrypted ----------
PukaraBSD's default is a root disk encrypted with a passphrase (decision
AF): without it, whoever takes the disk can read it and change it. The
installer asked "Encrypt the root disk with a (p)assphrase or (k)eydisk?"
and its default, no, was taken. A disk cannot be encrypted after the
install: the way to an encrypted disk is to install again and answer p.
  stop    halt now, to install again with encryption (the default)
  accept  keep this disk unencrypted; recorded as a departure from a default
Stop, or accept the unencrypted disk? [stop]

PukaraBSD setup stops the boot: the root disk is not encrypted (chosen: stop).
Nothing was changed, and setup is not done: it runs again at the next boot.
```

Note: the console clock shows CST in T2 against UTC elsewhere; the time zone answer from the installer, not a fault.

## Rubric

- **Security: good.** The questions are answered at securelevel 0 and the results made `schg` before the level rises to 2 (T6 shows writes refused afterwards). The release check runs first and stops the boot on a single non-immutable program (T7). Defaults are the safe ones: Enter on an unencrypted disk halts, and the 600-second fallback leaves everything off. Gaps: T3 has no verdict in this trial; the gate fallback is untested; the setup depends on `/etc/rc`'s order (keys 571, `rc.securelevel` 636, securelevel 639), which is unchanged in current OpenBSD but is an unguarded dependency.
- **Soundness: good, with limits.** Runs exactly once and says so on later boots; a failed or stopped run changes nothing and retries. The dry run found two ksh faults (alias `stop`, `set --`), both fixed before installs. Encryption cannot be fixed at first boot, only reported, so the installer's default `no` costs the user a reinstall: a weakness of keeping the installer unchanged.
- **Fitness: good.** OpenBSD's installer and ramdisk untouched beyond the alpha's four lines; 523 new lines, 30,720 bytes. The screen is plain and explains each choice. Open: T9 (upgrade) blocked by the harness, T3 to rerun.
