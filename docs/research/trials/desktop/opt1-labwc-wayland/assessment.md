# Desktop (6.3), option 1 (labwc on Wayland): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 2 | Users kept apart, but a same-user overlay read keys even with the hardened rc.xml |
| Ease of implementation | 2 | 2,025 lines of build scripts; several rounds; X4, X5, W8 never ran |
| Ease of maintenance | 2 | 97 packages and 816 listed entries to refresh at each release; two rc services |

## How secure the method is
- Held: another Unix user is refused at the socket, at ktrace and at kill (X9, `results.md`).
- Held: the security-context socket withholds overlay, toplevel and virtual-keyboard protocols (W5d).
- Held: zero vexec refusals under enforce at securelevel 2; 1,735 immutable files, all listed (W9, W2).
- Got through: overlay keyboard capture, also under the hardened `rc.xml` (W5a(3), X2).
- Got through: virtual-keyboard injection, window listing, same-user ktrace (W5c, W5, X3).
- The fix is configuration (confined clients), not a change of method, so 2, not 1.
- Not run: W3 positive control, W8 image gates, X4, X5, X6.
- No real graphics: QEMU has no DRM device, so DRM master drop and the real VT switch are untested.

## How easy it was to implement
- Size: build +2,025 -0; openbsd-patch, image, tools 0; docs +319 (trial-metrics). Ten commits.
- Fault: the FAT input disk shows 8.3 names in capitals; lookups fixed (test).
- Fault: the user was not in `_seatd`; setup script fixed (option's setup).
- Fault: `pkg_add` ran out of memory in single-user mode; data size limit raised (option's install step).
- Fault: the guest hung at X4 on unmount for 600 s; out disk empty (test harness).
- Still not working: X4, X5, W8 not run; confined-client setup not built.

## How easy it is to maintain
- Patch to OpenBSD's files: none.
- Own code: 2,025 lines of build and test scripts; nothing in `image`.
- Per release: refetch and verify 97 packages and 4 X sets, re-list 816 entries (1,735 merged lines).
- Services: seatd and messagebus rc scripts added; new groups `_seatd`, `_dbus`. Whether seatd runs as root is not recorded.
- Set-ID added: xlock, xterm, swaylock.
- Keys: none new; packages checked against OpenBSD's signed index.
- What breaks: package file lists change each release; the 65,536-line limit is checked (X8).
- Automated test: the trial's guest scenarios (b3, b4, b2), not in the release tests.
