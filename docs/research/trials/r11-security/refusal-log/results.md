# Trial r11-refusal-log: results

Run on 2026-12-06. Baseline (alpha image, shared R11 session):
`build/trials/r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`.
New design: `build/trials/r11-refusal-log/build/logs/session-rl-test3-20261206T192457Z.out` (line numbers below), a normal boot at securelevel 2, as root, on a throwaway layer
over the trial's image.

## What was implemented (userland only, 2 files)
- `scripts/alpha/site/install.site`: adds `kern.debug /var/log/kernel` to `/etc/syslog.conf` (the plan
  put this edit in `make-release.py`; install.site is smaller), creates `/var/log/kernel` (640 root:wheel)
  and sets `sappnd`.
- `scripts/alpha/site/etc/rc.securelevel`: at securelevel 0, before it raises the level to 2, makes sure
  the file exists with `sappnd`, then sends SIGHUP to syslogd.
- Applied to the trial's image in a `--single-user --persist` session (run `rl-apply`), not by a rebuild.
  The image is not rebuilt; the installer path of install.site did not run (the same lines ran by hand).
- `newsyslog.conf` is unchanged and does not name the file.

Left out: rotation. Nothing rotates or deletes `/var/log/kernel`; it grows until an operator prunes it in
single-user mode (securelevel 0, `chflags nosappnd`). The boot-time rename over 1 MiB of the plan was not
written, so RL-5 is NOT RUN. Size: one refusal line is 114 bytes (line 47); 300 unlimited refusal lines
would be about 34 KB. With the kernel's rate limit, the 300-run burst added 3,533 bytes (line 46), and this
boot's other kernel messages 7,086 bytes (line 4). At that rate 1 MiB is about 9,000 refusal lines.

## Results
| Test | New design | Baseline |
|---|---|---|
| RL-0 | PASS: file has `sappnd` (line 4), holds "vexec: mode 2, 798 hashes listed" (line 6) | not run |
| RL-1 | PASS: refusal (EPERM) logged in /var/log/kernel (line 12); listed /bin/echo runs (control) | in /var/log/messages |
| RL-2 | PASS: truncate (15), dd truncate (16), dd conv=notrunc (18), mv (20), rm (23), chflags nosappnd (25) all "Operation not permitted"; the earlier line is still there (33); control: truncating /var/log/messages works (35) | all succeed |
| RL-3 | FAIL on the plan's count: refused 1 -> 301 (43); file holds 30 refused lines (44) and 2 "not logged" lines summing 199 (45): 229 of 300 accounted for. The 71 missing are not lost by the file: the kernel's rate limit only reports a dropped count when a later line passes. The baseline shows the same gap (30 + 244 of 300). | same gap |
| RL-4 | PASS: after 6x `newsyslog -F` the refusal line is still in /var/log/kernel, 0 left in messages* (40) | 0 left |
| RL-5 | NOT RUN (rotation not implemented) | not run |

## Ways round it, as root at securelevel 2
- Edit `/etc/syslog.conf` (not immutable) and SIGHUP syslogd: the edit works and the next refusal is NOT
  recorded in the file (line 54). This gets through. Fix outside this method: make syslog.conf `schg`.
- Stop syslogd: the refusal goes to the console and stays in the kernel message buffer; after restarting
  syslogd it lands in the file (line 63). Only a buffer overrun while it is stopped would lose it (not tested).
- Restart syslogd: the next refusal lands (line 65); the earlier RL-1 line survives all of this (line 68).
- Root can append forged lines (allowed, by design).

## Rubric
- **Security:** the record cannot be removed or rewritten by root at securelevel 2; it can be cut off for the
  future by editing syslog.conf.
- **Soundness:** small, userland only; unbounded growth and the rate-limit count gap are open.
- **Fitness:** good, once syslog.conf is made immutable and a pruning step is written.

**Recommendation:** adopt, with `schg` on /etc/syslog.conf and a documented single-user pruning step.
