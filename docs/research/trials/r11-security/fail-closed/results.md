# Trial r11-fail-closed: results

Implementation: commits 0ddc4bc and 06e93a8 on trial/r11-fail-closed. New
release (make-release.py, source commit 06e93a8) and full image build
(make-image.py all) on the trial's layer; then `fc-run.py new` (9 boots,
one throwaway layer, each boot time-limited by the session tool and judged
from its console). Run log: `build/trials/r11-fail-closed/notes/runs/fc-new6.log` (stamp 20261206T201923Z); consoles
`build/trials/r11-fail-closed/build/logs/session-20261206T201923Z-fc-new-b1..b9.console.log`. Baseline (before the fix):
`build/trials/r11-fail-closed/build/logs/fc-baseline-20261203T054556Z.txt`.

| Test | New image | Evidence | Baseline |
|---|---|---|---|
| FC-0 | PASS: login, securelevel=2 mode=enforce hashes=798; unlisted probe "Operation not permitted" | build/trials/r11-fail-closed/notes/runs/fc-new6.log:20, build/trials/r11-fail-closed/notes/runs/fc-new6.log:29, build/trials/r11-fail-closed/notes/runs/fc-new6.log:31 | same |
| FC-1 bad signature | PASS: "THE VERIFICATION LIST DOES NOT VERIFY", single-user, no daemon, no login; only init/sh running | build/trials/r11-fail-closed/build/logs/session-20261206T201923Z-fc-new-b3.console.log:131; build/trials/r11-fail-closed/notes/runs/fc-new6.log:117, build/trials/r11-fail-closed/notes/runs/fc-new6.log:122 | login, unlisted program ran |
| FC-2 malformed line | PASS: "the kernel did not take the whole list", single-user | build/trials/r11-fail-closed/notes/runs/fc-new6.log:144 | login, unlisted program ran |
| FC-3 kctl missing | PASS: "pukara-kctl is missing or cannot be run", single-user | build/trials/r11-fail-closed/build/logs/session-20261206T201923Z-fc-new-b5.console.log:128; build/trials/r11-fail-closed/notes/runs/fc-new6.log:169 | login, unlisted program ran |
| FC-4 batch refused | PASS: stop, single-user (394 hashes loaded, mode off) | build/trials/r11-fail-closed/notes/runs/fc-new6.log:193, build/trials/r11-fail-closed/notes/runs/fc-new6.log:197 | login, unlisted program ran |
| FC-5 table filled before rc.vexec | PASS: "the table was filled or closed before the list was loaded", single-user | build/trials/r11-fail-closed/notes/runs/fc-new6.log:223 | login, enforce kept |
| FC-6 bsd.base kernel | PASS: "this kernel has no load-time verification", single-user | build/trials/r11-fail-closed/build/logs/session-20261206T201923Z-fc-new-b2.console.log:127; build/trials/r11-fail-closed/notes/runs/fc-new6.log:73 | login at securelevel 2, unlisted program ran |
| FC-7 mode off | PASS: "vexec.mode says 'off'", single-user | build/trials/r11-fail-closed/build/logs/session-20261206T201923Z-fc-new-b8.console.log:128; build/trials/r11-fail-closed/notes/runs/fc-new6.log:248 | login, unlisted program ran |
| FC-9 leave the shell | PASS: rc runs again and stops again | build/trials/r11-fail-closed/notes/runs/fc-new6.log:89-92 | - |
| FC-10 stopped state | PASS (as designed): securelevel 0, root shell on the console only | build/trials/r11-fail-closed/notes/runs/fc-new6.log:78 | - |
| FC-0 again | PASS: restored image boots to login, probe refused | build/trials/r11-fail-closed/notes/runs/fc-new6.log:270, build/trials/r11-fail-closed/notes/runs/fc-new6.log:280 | - |
| FC-8 boot files at securelevel 2 | BLOCKED: the test loop hung in the test tool twice (no answer in 600 s); only its positive controls ran (build/trials/r11-fail-closed/notes/runs/fc-new6.log:42, build/trials/r11-fail-closed/notes/runs/fc-new6.log:99) | notes/runs/fc-new4.log, fc-new5.log | - |
| FC-11, FC-12, FC-13 | NOT RUN | - | - |

Faults on the way: (1) harness: the trial's upstream/ lacked
8.0-amd64-SHA256.sig (a copy fixed it); (2) option: rc.vexec defined
`stop()`, which is a predefined ksh alias (`kill -STOP`): the first image
stopped at boot on a syntax error (fail-closed, but never verified the list);
renamed `die()` in 06e93a8; (3) tool: the FC-8 loop hangs.

Note on FC-1: by design the list is loaded and enforce set before signify
runs, so the stopped system holds the unverified list in enforce mode at
securelevel 0; the boot still stops.

## Rubric
- **Security:** every decisive failure case that failed open in the baseline
  now stops before any daemon or login (FC-1 to FC-7), with FC-0 as control.
- **Soundness:** proven on a booted image; one ksh alias pitfall found.
- **Fitness:** fits plan 26; costs a patched /etc/rc (derived at release time).

**Recommendation:** adopt. Run FC-8 with a fixed tool before relying on the
boot-file flags.
