# Desktop (6.3), option 2 (Xfce on X11): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | Same-user key capture and full screen dumps succeed, by X11's design |
| Ease of implementation | 2 | 1,988 lines of scripts, many rounds; Firefox never showed a page |
| Ease of maintenance | 2 | 179 packages and 1,420 listed files to refresh at each release; root set-ID helpers |

## How secure the method is
- Held: every new file listed and flagged; an unlisted copy refused, a write to a listed file refused (W2, D1 to D3).
- Held: no refusal from the desktop under enforce; runs with `wxallowed` off (W9, D4b).
- Held: another user or a client without the cookie is refused (W5 controls).
- Got through: a client with the cookie read typed text by XInput 2 and dumped the screen (W5a, W5b).
- Rated 1: these are ordinary requests of the X11 protocol, so the method allows them by design (`results.md`, verdict).
- `check-setuid.sh` fails, for a reason the results explain (W8).
- No real graphics hardware: QEMU only.

## How easy it was to implement
- Size: build +1,988 -2; openbsd-patch, image, tools 0; docs +881 (trial-metrics). 22 commits.
- Fault: `pkg_add` out of memory in single-user mode after 465 s; limit raised (option's install step).
- Fault: `fetch-packages.py` writes through the trial's linked `LIST` (test harness).
- Fault: `signify` refuses linked `.sig` files (test harness).
- Fault: Firefox started through `su` lacked `XDG_RUNTIME_DIR` (test driver).
- Fault: the D4b probe hung 600 s in run 1; W8, W9, D2 moved to run 2 (test driver).
- Still not working: Firefox never showed the page within 3,600 s (W4). Run 3 gave no result.
- `/usr/local` is 92 % full after install (W2).
- One install: 756 s, of which `pkg_add` 562 s (`notes/progress.md`).

## How easy it is to maintain
- Patch to OpenBSD's files: none.
- Own code: 1,988 lines of build and test scripts; nothing in `image`.
- Per release: refetch and verify 179 packages and 4 X sets, re-list 1,420 files (2,339 lines in all).
- Services: no new root process; Xorg runs as the user.
- Set-ID root helpers added: pkexec, polkit-agent-helper-1, dbus-daemon-launch-helper, libgtop_server2, and others.
- Keys: none new.
- What breaks: package file lists change each release; `/usr/local` has little room left.
- Automated test: the trial's `desktop-test.py` driver, not in the release tests.
