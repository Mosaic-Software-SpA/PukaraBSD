# R11, loader verifies kernel, option A (hashes in the loader): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | Every tested path refused a changed kernel, but K4d to K4g were blocked |
| Ease of implementation | 2 | Loader change, several rounds; the `/bsd.upgrade` handling still fails |
| Ease of maintenance | 2 | Patch to OpenBSD's loader; rebuild and sign the loader for every kernel |

## How secure the method is
- Held: tampered `/bsd`, `/bsd.openbsd`, `/bsd.evil`, `set image`, `set device`, device prefix, settings (results.md, K2, K3, K4a-c, K4h).
- Each with an old-loader control that boots the tampered kernel (K2-control, K3-control).
- Refusal fails closed: timeout off, no fallback (K2).
- The hash table is covered by Secure Boot: changed or unsigned loader is denied (K5a, K5b).
- Gap: an old signed loader is accepted until it is put in `dbx` (K5d to K5f).
- Not shown: ESP, raw partition, `/bsd.upgrade`, `boot.conf` paths; K4d to K4g BLOCKED by the test setup.
- `boot -d` reaches ddb with a listed kernel (K4x); that is the kernel's to close.

## How easy it was to implement
- Size: openbsd-patch +418 -0 (new patch 0201), image +0, tools +0, build +961 -0, docs +135.
- 235 non-blank, non-comment lines in the loader; loader grows by about 16 KB (K6).
- Fault: `signify` refused the symlinked `.sig` and the fetch script deleted links. Test harness's.
- Fault: a line count check broke on OpenBSD's padded `wc` output. Build script's; fixed.
- Fault: `fchmod` of `/bsd.upgrade` went to a handle with no `fchmod`. The option's own; `kv_fchmod` added (`a99d366`).
- Fault: a missing `strlcpy` declaration (`21d8f14`). The option's own.
- Fault: the tamper layer lacked the release `bsd.rd` (`a41df84`). The test's.
- Still fails: K4f-listed, `/bsd.upgrade` would start on every boot. For the cause see the private upstream note.
- Not run: boot delay, steps per update, `make-release.py --loader` (K6, K8).
- Build slots were contended: one build waited 885 s.

## How easy it is to maintain
- Patch to OpenBSD's files: 418 patch lines, in `sys/stand/boot/boot.c` and `sys/arch/amd64/stand/efiboot/` (`Makefile.common`, `conf.c`, new `kernverify.c`, `kernverify.h`).
- `boot.c` is shared loader code; it changes now and then between releases.
- Every kernel change, and so every release, needs a new loader with the new hashes, built and signed for Secure Boot.
- The signing key must be guarded.
- The loader build is not repeatable: the EFI files differ in the PE time stamp and checksum (K7).
- So a release's loader cannot be rebuilt and checked byte for byte until K7 is fixed.
- Each old signed loader must go into `dbx`, or rollback stays open (K5d).
- Automated test: partly, `loader-test.py`; its `*-verified` checks misread the console and must be fixed.
