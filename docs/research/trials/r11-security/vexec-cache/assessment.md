# R11, vexec-cache: assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Three attacks that ran on the alpha were refused in a run; NFS, FUSE and the securelevel drop not run |
| Ease of implementation | 3 | One small kernel change; one test fix before the run |
| Ease of maintenance | 3 | Inside PukaraBSD's own kernel file, but depends on vnode and UVM internals |

## How secure the method is
- On the alpha, three root attacks made the cache pass a changed program: `PWNED` ran (results.md, VC-2, VC-3, VC-4).
- The trial kernel refused all three, logged "not listed" or "mapped for writing" (results.md table).
- Trial log: `session-vc-trial-20261203T103328Z.out`, 72 ok, 0 FAIL.
- Controls and regressions passed (VC-1, VC-5, VC-7); VC-8 found no hole beyond the cache.
- Not run: NFS and FUSE (blocked), raw disk writes before securelevel 2, a drop below securelevel 2, a rebuilt release.
- Under the design those files are never cached; this rests on code reading, not a run.

## How easy it was to implement
- Size: openbsd-patch +101 -23 (patch lines in 0101), image +0, tools +321 -0, build +0, docs +115.
- Commits: plan and tests, implementation, one test fix, results.
- Fault: VC-8's pass rule was wrong before the trial run (`2d9e306`). The test's.
- Fault: the `signify` symlink problem in the harness, as in privileged-groups. The test's.
- What still does not work: no counter of cache hits; hits are shown only by timings.
- Cost: files outside the root disk are hashed every time, about 10 ms per MB-sized program.
- One kernel build took 337 s.

## How easy it is to maintain
- Patch to OpenBSD's own files: none new. All changes are in `sys/kern/kern_pukara.c`, PukaraBSD's own file inside patch 0101.
- But the code reads OpenBSD internals: the vnode's `v_id`, `UVM_VNODE_WRITEABLE`, `rootdev`, FFS flags.
- These internals sit in the memory and vnode paths, which change between releases; a rename shows as a build error, a change of meaning does not.
- Own code that ships: about 93 added, 19 removed patch lines, mostly comments.
- Work per release: none beyond fitting patch 0101.
- Keys or secrets: none.
- Automated test: yes, `prototype/kernel-tools/vexec-cache-test.sh` with the helper `vexec-mapwrite`.
