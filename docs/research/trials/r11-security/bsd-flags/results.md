# Trial r11-bsd-flags: results

Implementation: commit ad0a558 (boot.files, make-release, install.site,
check-immutable). Run on 6 December on a **full image build** (not a
single-user session: the change alters the signed list, /etc/rc and
install.site, which only a new release and install exercise). The build
printed "922 files made immutable" and "4 boot files made immutable, 0
failures" (notes/runs/build3.log, untracked).

New image log: `build/trials/r11-bsd-flags/build/logs/r11-new-flags-20261206T200159Z.txt` (consoles beside it, `session-20261206T200159Z-r11-new-flags-b*.console.log`).
Baseline (positive control): `build/trials/r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`.

| Test | New image | Baseline (control) | Verdict |
|---|---|---|---|
| BF-0 | boots to login twice; mode=enforce hashes=801 (799 + 2 kernels); no `chmod: /bsd` or `ln: /bsd` error on either console (log lines 8-16, 86-94) | boots | PASS |
| BF-1 | list holds /bsd, /bsd.base, /bsd.rd with the files' hashes; schg (131072) on all three, /bsd.booted (inode 4 = /bsd), /bsd.upgrade (mode 0), /etc/boot.conf; check-immutable exits 0, "922 ... and 4 boot files" (lines 19-33) | 0 list lines, flags 0 | PASS |
| BF-2 | cp, redirect, dd, mv -f over, mv away, rm -f, ln -f, chflags noschg, chmod, touch on /bsd all "Operation not permitted"; hash, inode, mode unchanged; same for /bsd.base, /bsd.rd, /bsd.booted (lines 37-57) | touch/chmod succeed; replaced /bsd boots | PASS |
| BF-3 | single-user: noschg, cp succeed, hash changes, original restored with schg (lines 129-132) | - | PASS |
| BF-4 | append to /etc/boot.conf refused (line 62); next boot runs sr0a:/bsd, boot.conf unchanged (lines 87, 103) | boots /bsd.planted | PASS |
| BF-5 | cp/chmod/rm of /bsd.upgrade refused (64-69); loader prints "/bsd.upgrade is not u+x" and boots /bsd (line 87) | loader switches to /bsd.upgrade | PASS |
| BF-6 | reorder_kernel "kernel relinking done" at each boot (lines 77, 110-112); `install -F -m 700 /bsd.base /bsd` fails "rename ... Operation not permitted" (line 70) | relinking done | PASS, with a caveat |
| BF-7 | /bsd.sp absent (line 78); grep of base files not run | absent | NOT RUN (partly) |
| BF-8 | (a) "savecore: no core dump" each boot (lines 13, 91); (b) real dump not run | (a) same | (a) PASS, (b) NOT RUN |
| BF-9 | boot-test.py | - | NOT RUN (budget) |

BF-6 caveat: the alpha ships a no-op relink kit (make-release.py
noop_relink_kit), so reorder_kernel never writes /bsd. With a real kit it
would fail at every boot, safely (the install -F test shows /bsd stays as
it was), but it would log a failure each time. Flags and real relinking
cannot both be had; decision U (signed relinked kernel) must pick.

Test faults on the way: the trial's upstream/ lacked the arch SHA256.sig,
and a symlink to it is refused by signify (O_NOFOLLOW): copied it (trial
only). The first guest run hung in BF-2: `mv` asks "override?" on the
console tty for an unwritable target; `mv -f` used instead.

## Rubric
- **Security:** closes the kernel swap, boot.conf and /bsd.upgrade
  bypasses that the baseline shows, at securelevel 2, as root.
- **Soundness:** coexists with the alpha's no-op relink and with savecore
  (a); conflicts with a real relink kit by design (fails safe).
- **Fitness:** small change in PukaraBSD's own files and one anchored edit of /etc/rc.

**Recommendation:** adopt. Settle relinking under decision U.
