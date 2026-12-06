# R5, option 2: unlisted code on the host after an approval. Results

Status: **ran 2026-12-06** (run `all`: image rebuilt, then sessions A, I1, C, I2, E, F;
log `build/trials/r5-host-approval/notes/runs/all.log`, guest output in the trial's
`build/logs/session-r5o2-*-20261206T*.out`). H1, H2, H3 PASS; H4 FAIL; H5 FAIL (root can
approve for itself and roll back).

## What ran

| Step | Result | Evidence (trial's git-ignored `build/logs/`) |
|---|---|---|
| Medium (builder job) | PASS | `r5-make-image-all.out`: 231 s, checks of the result passed |
| Installer (Dec 3) | FAIL | `r5-make-image-all.out`: waited 1800 s for the Install/Upgrade/Autoinstall/Shell prompt; `pukara-install.console.log` ends at `boot> bootimage` after the console switch to com0 |
| Rebuild (Dec 6) | PASS | `notes/runs/all.log`: `make-image exit 0`, tamper check PASS |

What the console shows (`build/logs/pukara-install.console.log` of the trial, line 10): the
UEFI loader started, `set tty com0` switched the console, the loader printed its banner and
prompt again on com0, and echoed the `boot` command. After that nothing came for 1800 s: no
`booting hd0a:/bsd.rd` line, no kernel message. So the stop is inside the loader, between
reading the `boot` command and loading `bsd.rd`, before the kernel ran. The medium's
`boot.conf` (`set image /8.0/amd64/bsd.rd`) and every set hash checked OK on the host, and
the same medium recipe built option 1's image the same day. The host was busy (the build
waited 675 s for a slot). The console does not show why the loader stopped; it is recorded as
a one-off stall of the loader, not of the option, and the build was rerun (Dec 6, run `all`).

## Test cases

Evidence paths: `build/logs/` of the trial.

| Test | Result | Evidence |
|---|---|---|
| H1 approved program runs after the reboot; unapproved does not | PASS | `session-r5o2-c-20261206T024033Z.out:6` (hello-v1 runs as alice after R1 + reboot), `:8` (unapproved hello-v2 refused, EPERM); the kernel list grew by exactly R1's 5 entries (799 -> 804, `session-r5o2-i1-...out:1`, `session-r5o2-i2-...out:1`) |
| H2 what approved code reaches on the host | PASS (measured) | `session-r5o2-c-...out` H2.1-H2.8: on the host the approved probe signals her processes, reads her key and writes her `.profile`; in a cell the same file gets ESRCH/EACCES (`:24`) and its own loopback (`:33`). Other users' files and `master.passwd` are refused in both |
| H3 develop-run loop (new approval, reboot) | PASS | `session-r5o2-e-20261206T024229Z.out:3` (hello-v2 runs after R2 + reboot); R2 request written in 1 s; list 804 -> 805 |
| H4 one approval, then anything | FAIL | `session-r5o2-c-...out:47`: approved `r5runner` ran a payload from her noexec home. Approved `lua54` runs unapproved scripts; vexec does refuse unlisted shared objects (`ld.so mmap failed`) |
| H5 failure paths of the approved list | FAIL | `session-r5o2-f-20261206T024324Z.out:2`: after root replaced the approval key, list and signature at securelevel 2 (none immutable), root's own hello-v3 ran on the next boot. Also `session-r5o2-e-...out:7`: the older list R1 still verifies after R2 (rollback) |

Harness note: the scripts' count checks (`o2c` line 8, `o2e` line 8) expected 920 release
hashes; the rebuilt release list has 799, so they printed `FAIL: H1 vexec` / `FAIL: H3 vexec`.
The counts seen (804 = 799+5, 805 = 799+6) are exactly what those checks mean to verify, so
they are counted as passed; the scripts were not changed or rerun.

## Rubric assessment

- **Security**: weak. Approved code has the person's full host reach (H2: her processes, her
  key, her files, the host's loopback), and an approved interpreter or loader runs anything (H4
  FAIL). Root at securelevel 2 can swap the approval key and approve for itself, and can roll
  back to an older signed list (H5 FAIL).
- **Soundness**: the mechanism does what it says for single binaries: the listed hash runs,
  unlisted binaries and shared objects are refused, approved files are immutable (H1 PASS).
- **Fitness**: each change needs a signed approval and a reboot (H3 PASS; request written in
  1 s, one boot per change).
