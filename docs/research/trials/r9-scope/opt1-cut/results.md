# R9, option 1 (cut the scope): results

The option was written out (`draft.md`) and applied to the decision list
(`application.md`), and the brief's one measurement was run on this branch:
relinking turned back on in a trial image at maintenance time, then a normal
boot under enforce at securelevel 2. Paths below are under
`build/trials/pol-r9-cut/build/` (the trial's `PUKARA_BUILD`).

## What was written
| File | Lines | Commit (branch `trial/pol-r9-cut`) |
|---|---|---|
| `test-plan.md` | 147 | 9000cff |
| `draft.md` (row BY; BP, AN, U, BA, BW, X; plan 01, "Cuts"; three definitions) | 67 | 4e93235 |
| `application.md` | 151 | 4e93235 |
| `relink/`: `probe.sh` 62, `m1-enable.sh` 23, `m3-inspect-and-flag.sh` 32, `make-inputs.py` 60, `boot-watch.py` 165, `kit-job.sh` 28 | 370 | 72594bd |
| `relink/`: `k1-kernel-kit.sh` 14, `k2-wait-relink.sh` 34, `k3-check.sh` 26 (not run) | 74 | 74c22c9 |

## Paper results
| Test | Result | Evidence (`application.md`) |
|---|---|---|
| R9-T1 architectures | **PASS** | Findings 35 and 36 resolved; nothing given up on a machine today (no tier-1 protection runs on arm64 or riscv64); whether the business has arm64 machines is unknown (item 17) |
| R9-T2 sanitizer and fuzzing | **PASS**, with a dependency | The cut moves work and removes none: J and I must exist before the first promotion, and every useful machine runs promoted code. It needs cut 4's host to be run in a useful time |
| R9-T3 relinking | **PASS** | The measurement (below): relinking cannot come back before U and BW; given up precisely: per-boot link order of the kernel, `ld.so`, `libc`, `libcrypto` and twelve programs; mapping randomization stays |
| R9-T4 builder and test host | **PASS** (PENDING the inventory) | Bounded by wiping, no other use, no release key, the reproducible build; impossible if the business has no spare machine with hardware virtualization |
| R9-T5 consistency | **PASS** | AC, the package toolchains and the TPM driver stay open by name; the third audit states the sanitizer cut two ways (item 9 and R9) |
| R9-T6 gaming and creep | **PASS** for the draft | The audit's wording answers none of seven questions ("promoted" is defined nowhere in the plans); the draft answers all |
| R9-T7 fitness | Recorded | Removes two architectures' builders and ports, U's work and a purchase from the path |
| R9-PC positive control | **PASS** | AD, K revised, S unchanged |

## The measurement
"Back on" undid exactly what the alpha did and nothing else: the
`library_aslr=NO` line removed from `/etc/rc.conf.local`, and
`/usr/share/relink/usr` restored from `base80.tgz` (32 members, 15 kits,
checked against `upstream/SHA256.lock`). No flag, list entry or mode was
changed by hand.

| ID | Run | Result | Evidence |
|---|---|---|---|
| R9-M0 positive control | 20261203T034331Z | **PASS.** Login in 36 s; securelevel 2; `mode=enforce hashes=798 refused=0`; the 15 targets (`ld.so`, `libc`, `libcrypto`, the twelve relinked programs) listed and `schg`; `/bsd` `5b1a5000…`, no flags, equal to `/var/db/kernel.SHA256` | `logs/boot-watch-r9-m0-baseline-20261203T034331Z.txt`, `.out` |
| R9-K0 kernel kit | builder job | **PASS.** The prototype kernel's objects packed as `update-link` does: 2488 entries (693 MB), `kernel.tgz` 191 MB, sha256 `b135ae77…`; the builder's `bsd` is `5b1a5000…`, the release's own; 221 s | `logs/builder_clean-r9-k0-kit.console.log`; `work/r9-k0-kit-out/` |
| R9-M1 enable (single-user, persisted) | 20261203T034437Z, then 20261203T053306Z | First attempt **FAIL** (harness): the boot loader received `boot -sb` (a garbled command under host load), no boot in 1800 s, exit 70, image untouched. Second attempt **PASS**: line removed, kits restored, targets unchanged | `logs/session-20261203T034437Z-r9-m1-enable-s.console.log`; `logs/session-r9-m1-enable-20261203T053306Z.out` |
| R9-M2 normal boot (persisted) | 20261203T054005Z | The relink ran at securelevel 0 before the list was loaded and completed for all 15 targets: `reordering: ld.so … libc libcrypto ssh-agent smtpd-ca … httpd smtpd sshd.` (the console also shows one error message in the `ld.so` step) Early daemons started (`syslogd pflogd ntpd`). The list loaded and enforce came on (`pukara: mode=enforce hashes=798 refused=0`). From then on every dynamically linked program was killed: `Abort trap` after `rc.securelevel`, after "preserving editor files", in "starting network daemons" (smtpd's `rc.d` script printed its usage), in "starting local daemons" (cron's likewise), and after the final `date` (`reorder_kernel`, started in the background). **No login prompt in 2400 s** | `logs/session-20261203T054005Z-r9-m2-relink.console.log`; `logs/boot-watch-r9-m2-relink-20261203T054005Z.txt` |
| R9-M3 collect (single-user, throwaway) | 20261203T103452Z, then 20261203T104915Z | First attempt **FAIL** (harness): the file systems were unclean after M2's hard stop, the session's `fsck -p \| tail` failed before `/usr` was mounted, exit 70. Second attempt **PASS**, with `relink/single-user-fsck.py`: securelevel 0, `mode=off`; all 15 targets changed (0 with their listed hash), none flagged; `/bsd` still `5b1a5000…`, no flags; `ld.so.save` absent; `relink.log` ends in `Abort trap`; `/var/log/messages` holds 848 vexec refusals, all `not immutable`, all for `/usr/libexec/ld.so` as interpreter | `logs/session-20261203T103452Z-r9-m3-inspect-s.console.log`; `logs/session-r9-m3b-inspect-20261203T104915Z.out` |
| R9-M4, R9-M5 (re-flag, boot, collect) | — | **NOT RUN**: the coordinator asked the trials to finish | — |
| R9-K1 to K3 (kernel relink at securelevel 2) | — | **NOT RUN**, same reason; the kit (K0) and the scripts (74c22c9) are ready | — |

### The claims
- **C1, "the relink fails on immutable files": FALSE.** The relink runs at
  securelevel 0, when the immutable flag can be cleared, and it completed
  for all 15 targets (M2). Afterwards none of the 15 is immutable (M3): the relink leaves them unflagged, and enforce refuses them for that.
- **C2, "relinked libraries are refused as not listed": NOT SHOWN.** All
  848 refusals were `not immutable`, which the check tests first (M3). The
  relinked files are not on the list (15 of 15 hashes changed), so "not
  listed" would follow once they are flagged; that is M4, not run.
- **C3, "the boot breaks": TRUE.** No login prompt in 2400 s; every
  dynamically linked program started after enforce mode was killed (M2).
  Single-user mode, with enforce off, reached a shell again (M3).
- **C4, "`reorder_kernel` replaces `/bsd` under enforce at securelevel 2":
  NOT RUN.** The sources say it would: it runs after `rc.securelevel`, and
  `/bsd` is neither listed nor flagged (third audit 1.3; M0 shows no flags).

### Other findings
1. **Relinked code runs unverified before the list is loaded.** `syslogd`,
   `pflogd` and `ntpd` were started after the relink and before
   `rc.securelevel`, so they ran the relinked libraries for the whole uptime
   with nothing checking them. This is the third audit's "the list loads
   late" made concrete: anything started before the list runs whatever is on
   disk.
2. **The no-op kernel kit reports a relink that did not happen.** On every
   boot `relink.log` ends with "Kernel has been relinked and is active on
   next reboot." and syslog records "reorder_kernel: kernel relinking done",
   while `/bsd` keeps the release's hash (M0). An operator reading either
   would believe the kernel is relinked. The alpha's `noop_relink_kit`
   (`scripts/alpha/make-release.py` at d48e75f, line 483) should make the log say that
   relinking is off; not changed here.
3. **The refusals did not reach the console.** M2's console has no
   `vexec: refused` line; the kernel's refusals go to the system log only, so
   at the console a broken machine shows only `Abort trap`.

## Deviations from the plan
- M1 needed a second attempt (harness, as recorded above).
- M3 was run as a throwaway session, since M4 was not run, and needed a
  second attempt with an fsck wrapper (`relink/single-user-fsck.py`).
- M4, M5 and K1 to K3 were not run, on the coordinator's instruction to
  finish; C2's "not listed" case and C4 are therefore not measured.

## Measured costs
M0: login 36 s after the passphrase. M2: from boot to the end of `rc` about
63 s; the session then waited its full 2400 s. K0: 221 s for the kit job.
M1's failed first attempt cost 1800 s. All under TCG, without hardware
virtualization.

## Assessment by the rubric
- **Security.** No invariant is weakened by the cuts. The measurement shows
  that the one cut that looks like a loss (relinking) is not one in practice:
  switched on without U and BW, relinking runs unverified code in early
  daemons and leaves a machine that cannot start a dynamically linked
  program. What is given up is stated precisely in `application.md` (R9-T1,
  T3, T4).
- **Soundness** (internal consistency, resistance to gaming). Consistent
  after the draft; the draft's definitions answer every gaming question that
  the audit's wording leaves open.
- **Fitness.** Removes the most work of the two options; the sanitizer cut
  moves work rather than removing it; the builder cut waits for the
  inventory.
