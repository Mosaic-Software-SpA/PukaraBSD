# R11 security, no-wxallowed: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | No mount is wxallowed and the probe is refused; but root at securelevel 2 can remount wxallowed (WX-3). |
| Ease of implementation | 5 | 41 lines of install.site; worked on the first run, no fault. |
| Ease of maintenance | 3 | Own file only, no patch, no key; but scale 4 needs an automated test and none checks fstab yet. |

## How secure the method is
- WX-0: after a normal boot no file system carries wxallowed (results.md, WX-0).
- WX-1: the WXNEEDED probe in /usr/local is refused; positive control WX-2 shows the same
  probe allowed once wxallowed is back (notes/runs/wx-run.log of the trial).
- WX-3 failed: root at securelevel 2 remounts /usr/local with wxallowed (exit 0, option shown).
  The probe was then stopped by load-time verification, not by this option.
- So the option holds against non-root and against accident, not against root. A small
  change outside the option (refusing the remount at securelevel 2) fixes it; hence 3.
- Not run: the edit inside a real installer run (hand-applied, shown byte-identical).

## How easy it was to implement
- Size: trial-metrics: openbsd-patch +0 -0, image +41 -0, tools 0, build 0, docs +58.
- What went wrong on the way: nothing in the option. One test-script slip (a wrong
  pukara-kctl verb in WX-4's extra line), no effect on results.
- What still does not work: the remount gap (WX-3), which is not in this option's code.
- One build-and-test cycle takes: two guest boots, about 1 minute (no image build).
- Rating 5: under 50 shipped lines and right on the first run.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: 41 lines in scripts/alpha/site/install.site.
- Work repeated for each release: none, unless the installer's fstab format changes.
- Keys or secrets added: none.
- Breaks without notice if: the installer renames the option or stops writing fstab the same
  way; install.site then fails closed (it greps for wxallowed and exits 1).
- Automated test: no. The boot test does not yet check `mount | grep wxallowed`; adding it is
  one line.
