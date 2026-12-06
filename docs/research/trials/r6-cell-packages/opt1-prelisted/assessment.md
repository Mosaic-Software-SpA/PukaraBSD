# R6, option 1 (the curated set pre-listed in the release): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | By design root at securelevel 2 can install and run any listed interpreter without a reboot (K5) |
| Ease of implementation | 3 | 380 own lines, several rounds of fixes; K2, K8 and G1 never ran |
| Ease of maintenance | 3 | List built by the release step, no key; removal of flagged packages is broken (K6a) |

## How secure the method is
- Held: one-byte-changed copy refused, with control (K3a; r6k2 console log :200-201).
- Held: a listed file refused until immutable (K4a; :204, :211).
- Held: hashes match the package bytes for all 36 packages (K9a; notes/curated-pkglist.err).
- Got through, by design: `python3.14 -c` and `node -e` installed and run by root at securelevel 2 (K5; r6k3 :193, :199).
- Side effect: python ctypes hangs on refused mmap, about 119,000 refusals (K5; r6k3 :196, :202).
- Not run: K2, K8, G1, C1 (a).
- Reason for 1: the method widens the host at run time to all 508 listed files, interpreters included.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +18 -2, tools +0, build +362 -6, docs +179; 4 commits.
- Fault: symlinked SHA256.sig refused by signify (fetch and image build). Test harness's; fixed by copying.
- Fault: guest hung an hour on python's ctypes in run r6k2. Option's side effect; test got a 180 s alarm.
- Fault: test called `pukara-kctl` without its path; `cell-exec` given wrong arguments. Test's.
- Fault: two release runs gave different site sets; the repeat ran without `--curated`. Test's.
- Still not working: removal at securelevel 2 leaves flagged files (K6a); ctypes hangs.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: 18 image lines; 362 build lines (pkglist.py, make-release.py --curated).
- Work for each release: refetch and relock the curated packages; one automatic list step in the release.
- Work for each package: add it to the curated set and relock (31 lock lines today).
- Keys or secrets added: none beyond the release key.
- Breaks without notice: pkg_add/pkg_delete layout and @sha lines; K9 would catch the hashes, nothing catches K6.
- Automated test: partly, a boot-test.py change; the guest sessions are manual.
