# Trial r11-refusal-log: test plan

Written on 2026-12-03, before the implementation, on branch `trial/r11-refusal-log` made from the alpha commit `d48e75f`.

## The item, in the audit's words
Third audit, section 5, R11: "keep a lasting record of refusals". Today the kernel writes each refusal of load-time verification with `log(LOG_WARNING, "vexec: ...")` (patch 0101), rate-limited (`ppsratecheck`, VEXEC_LOGPPS) with a line "vexec: N lines not logged" for what the limit dropped. `syslogd` takes kernel messages to `/var/log/messages` (OpenBSD 8.0 `syslog.conf`: `kern.debug ... /var/log/messages`). Root can truncate, rewrite or remove that file at any securelevel, and `newsyslog` rotates it (300 KB, 5 old files kept), so the record of a refusal does not last.

## What it must achieve
1. Every refusal, and every "N lines not logged" line, is written to a file that root cannot truncate, rewrite, rename or remove while the system runs at securelevel 2.
2. Rotation never removes that record behind the person's back: no automatic deletion; `newsyslog` does not touch it.
3. Nothing else about logging changes: `/var/log/messages` keeps its lines and its rotation.

## Design to be tested
- `make-release.py` adds one line to OpenBSD's `/etc/syslog.conf` (an anchored, derived edit, as for `smtpd.conf`): `kern.debug	/var/log/kernel`. Every kernel message goes there too, with the `vexec:` lines; `syslogd` opens log files with `O_APPEND`, which an append-only file allows.
- `install.site` creates `/var/log/kernel` (mode 640, root:wheel) and sets `sappnd` (system append-only): at securelevel 1 and above it can only be appended to; the flag cannot be cleared.
- `/etc/rc.securelevel` (runs at securelevel 0, before it raises the level to 2): makes sure the file exists and carries `sappnd`; when it is over 1 MiB, renames it to `/var/log/kernel.N` (the next free N), makes a new one, sets `sappnd` on both and sends `SIGHUP` to `syslogd`. Old files are never deleted automatically; an operator removes them in single-user mode.
- `newsyslog.conf` does not name the file (unchanged); if root added it at securelevel 2, the rename would fail and nothing would be lost.

Alternatives considered:
| Option | For | Against |
|---|---|---|
| **append-only `/var/log/kernel`, rotated at boot only, never deleted (chosen)** | survives root at securelevel 2; small change | grows until an operator prunes it; root can still append forged lines (but not remove real ones) |
| `sappnd` on `/var/log/messages` | no new file | breaks `newsyslog`'s rotation of a busy file |
| rotate by size with a fixed number kept | bounded disk use | root appends junk and reboots N times to push a real line out |
| also send `kern.warning` to `/dev/console` | an outside record when the console is logged | console noise; only useful with a serial logger |

Limits that stay (stated, not tested as fixed): root can stop `syslogd` or change `syslog.conf` and send `SIGHUP`; refusals after that are not recorded in the file (with `syslogd` gone the kernel prints `log()` lines on the console). Root can fill `/var`. Root can append lines that look real.

## Environment
- Baseline: the alpha image on throwaway layers (no rebuild).
- New: the alpha image with this trial's changes applied in single-user mode at securelevel 0, on a throwaway layer: the derived `syslog.conf`, the new `rc.securelevel`, and `/var/log/kernel` created with `sappnd`, exactly as `install.site` does. This is faithful because none of these files is on the list or flagged, and the rebuilt image would differ only by them; the trial says so in the results.

## Test cases (baseline and new)
- **RL-0.** After boot, the file exists with `sappnd`, and holds this boot's line "vexec: mode 2, N hashes listed".
- **RL-1.** An unlisted program is run at securelevel 2 (a changed copy of `/bin/echo` under `/usr/pukara/test-work`): its "vexec: refused exec ..." line is in the file (baseline: in `/var/log/messages`).
- **RL-2.** Root at securelevel 2 tries: `: >FILE`, `dd if=/dev/null of=FILE` (truncate), `dd conv=notrunc` (rewrite the first bytes), `rm`, `mv`, `chflags nosappnd`. Each must fail with "Operation not permitted" and the refusal line must still be there (baseline: the same on `/var/log/messages`, where they succeed).
- **RL-3.** A burst: the unlisted program run 300 times in a loop. The file holds "vexec: N lines not logged" lines, and refused lines plus the sum of N equal the increase of `refused=` in `pukara-kctl vexec-status`.
- **RL-4.** `newsyslog -F` six times at securelevel 2: baseline: the refusal line is gone from `/var/log/messages*`; new: `/var/log/kernel` is untouched.
- **RL-5.** Rotation: root appends 1.1 MiB to the file (allowed), the system reboots: `/var/log/kernel.0` holds the old lines with `sappnd`, the new file has `sappnd` and this boot's lines, and root at securelevel 2 cannot remove `kernel.0`.

## What this trial cannot test
- A rebuilt image (the implementation is applied in single-user mode, see Environment); the release is built on the host to check the derived `syslog.conf`.
- A kernel message buffer overrun before `syslogd` reads it.
