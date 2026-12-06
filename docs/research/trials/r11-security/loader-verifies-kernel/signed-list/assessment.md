# R11 the loader verifies the kernel, option B (signed kernel list): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Every decisive attack refused in a run, with positive controls; K4f, K4g and K5 not run. |
| Ease of implementation | 2 | Large loader patch (2,118 lines, Ed25519 copies included); one build fix, then it worked. |
| Ease of maintenance | 2 | A loader patch to carry each release, and a new key to guard (the kernel-list key). |

## How secure the method is
- Held: a tampered `/bsd`, an unlisted genuine OpenBSD kernel, `/bsd.evil` by path, `set image`, `set device`,
  device prefixes, the ESP and a raw partition: all refused (`loader-k2-20261206T193608Z.console.log`).
- Held: a changed list, a list signed with another key, a list below the sequence floor, no list, a signed
  file without the purpose line (`loader-k3a` to `loader-k3e` console logs). Each refused even the genuine `/bsd.base`.
- Positive controls: the listed `/bsd` boots (K1a), `/bsd.base` boots after refusals (K2b), and a correctly
  signed newer list makes the same loader boot a new kernel (K6u).
- K6u also shows the risk: the kernel-list key alone decides what boots, until the loader is replaced.
- Not run: K4f (`/bsd.upgrade`), K4g (`/etc/boot.conf`), K4x, K5 (Secure Boot on the new loader), timing, K7.
- All logs are under `build/trials/r11l-signed-list/build/logs/` (not tracked); see results.md.

## How easy it was to implement
- Size (trial-metrics): openbsd-patch +2,118; image 0; tools 0; build +1,046 (driver, guest scripts,
  build and signing scripts); docs +78 before this file.
- Fault (option): `strchr` is not in the loader's libsa; link failed. Replaced by a loop. One round.
- Fault (test): a single-user prep boot over the tampered layer stops at `boot>`, because the new loader
  refuses its `/bsd`. Fixed by preparing list layers over the trial image in one session.
- What still does not work: nothing seen; cases not run are listed above.
- One cycle: loader build about 6 minutes in the builder; install 30 s; each case 1 to 5 minutes.

## How easy it is to maintain
- Patch to OpenBSD's own files: 2,118 patch lines, mostly new files in `sys/arch/amd64/stand/efiboot/`
  (Ed25519 and field arithmetic copied unchanged from `usr.bin/signify`), plus `Makefile.common`, `conf.c`
  and `sys/stand/boot/boot.c`.
- Own code that ships: the loader patch only; `sign-kernel-list.sh` runs at release time.
- Per release: rebuild and re-sign the loader; sign a new list with a higher sequence for each kernel change.
- Keys added: the kernel-list signing key (test key here). Its theft lets any kernel boot.
- Breaks without notice: changes to `boot.c`, the loader's file system table or libsa. The build or the
  K1/K2 driver run would catch most; the driver is not part of an automatic release test.
- Automated test: `scripts/alpha/loader-test.py` (manual run, not in the release pipeline).
