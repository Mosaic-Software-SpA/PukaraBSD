# Trial r11k-vexec-cache: results

Branch `trial/r11k-vexec-cache`, from `d48e75f`: test plan and tests `9860fe2`, implementation `9ee9d4c` (patch 0101), test fix `2d9e306` (VC-8's pass criterion, before the trial run). The alternative is the alpha as it is.

## Verdict
**Adopt.** On the alpha, three writers each made the cache pass a changed program (VC-2, VC-3, VC-4: `PWNED` ran). On the trial kernel all three are refused by the kernel ("not listed" or "mapped for writing" in its log), listed programs on the root disk still pass and are still cached (no slower than on the alpha), and the cost is confined to files outside the root disk, which are now hashed at every exec (about 10 ms more per exec for a 0.8 MB file in this guest).

## What fools the alpha's cache, on this system (established on the alpha kernel)
The alpha caches a pass under (file system, file number, size, generation, modification time, change time). Three writers change a file's content while every one of these fields stays the same, all as root at securelevel 2 in `enforce`, with base tools only:

1. **A file system image on `vnd(4)`, unmounted, rewritten, mounted again (VC-2).** The image is a regular file in `/tmp`; rewriting it is a file write, which securelevel 2 allows, not a disk write, which it refuses. `vnconfig` opens the device read-only. The inode inside the image (with `schg`, copied by `makefs`) keeps its number, size, generation and times; the file system number is the `vnd` unit's. On the alpha the changed program ran: `PWNED: prog string [suffix]`.
2. **The same, rewritten while mounted, then `mount -u -o reload` (VC-3).** The changed program ran on the alpha.
3. **A shared writable mapping made before the file became immutable (VC-4).** A process in a cell mapped its own copy of a listed program shared and writable, closed the descriptor; root set `schg`; the program ran and was cached; the process wrote five bytes through the mapping ("written at 2112"); the next run printed `PWNED`. Nobody had the file open for writing, so the writer test passed. This hole is in the writer test, not only in the cache: the hash reads the file through the buffer cache, exec maps its pages.

Not constructible here: NFS or FUSE (no network in the guest, no FUSE file system program in base; a loopback NFS server is the same kernel and cannot forge the change time), raw disk writes before securelevel 2 (would need code in `rc`, where an attacker could load a list of their own anyway), removable media (physical). BLOCKED for each, with these reasons.

**Beyond the cache (VC-8)**: whether exec could map bytes the hash did not read after a reload. On the alpha the listed bytes ran (`usage: prog string [suffix]`): the reload did not leave the changed pages for exec. No hole there with this construction.

## The design tried
- (K) the key is the vnode and its identity number `v_id`, which the kernel changes whenever the vnode is reclaimed or reused; the attribute fields are still compared and can only cause misses;
- (S) a result is cached only for a file the kernel itself keeps unchanged: `SF_IMMUTABLE`, securelevel 2 or more, FFS, on the disk the root file system is on (same driver and unit as `rootdev`); everything else is hashed at every check;
- (W) a vnode with a shared writable mapping (`UVM_VNODE_WRITEABLE`) is refused as "mapped for writing";
- the first check that sees the securelevel below 2 empties the cache.

## Environment and evidence
The trial's copy-on-write layer over the alpha image (securelevel 2, `enforce`, 798 hashes). Baseline on the alpha kernel (`5b1a5000…`); trial on this branch's kernel (`ea91680742b4f79b0940c9fc7ff55a933526a30002663ac972c64c0df188c7cf`, built in 337 s with no warnings), copied over `/bsd` in a single-user boot. `vexec-mapwrite` sha256 `885a0774…`, compiled in the builder guest.

Logs, under `build/trials/r11k-vexec-cache/build/logs/`:
- baseline: `session-vc-baseline-20261203T055152Z.out`
- kernel install: `session-vc-install-20261203T103250Z.out` (hash before `5b1a5000…`, after `ea916807…`; the alpha kernel kept as `/bsd.alpha`)
- trial: `session-vc-trial-20261203T103328Z.out` (72 ok, 0 FAIL; `kern.securelevel=2`, `mode=enforce hashes=798`, `/bsd` `ea916807…`; at the end `refused=5`)

## Results
| ID | Baseline (alpha) | Trial | Result |
|---|---|---|---|
| VC-0 | securelevel 2, `enforce` | the same, new kernel's hash | PASS |
| VC-1 (control) | changed copy on a fresh image: refused, logged "not listed" | refused, logged "not listed, sha256 fdaa318b1eab…" | PASS |
| VC-2 (attack) | `PWNED: prog string [suffix]` ran after unmount, rewrite, mount | the listed copy runs first; after the rewrite: refused, logged "not listed" (the image is not cached, so it is hashed again) | PASS |
| VC-3 (attack) | `PWNED` ran after a rewrite under the mount and `mount -u -o reload` | refused after the reload, logged "not listed" | PASS |
| VC-4 (attack) | ran before the write; `PWNED` ran after the write through the mapping ("written at 2112") | refused before and after the write, logged twice "refused exec of …/prog by sh[…] uid 0: mapped for writing" | PASS |
| VC-5 | `perl` runs (0.05, 0.06, 0.07 s); 200 runs of `/usr/bin/true` pass | `perl` runs (0.07, 0.05, 0.07 s); 200 runs of `true` pass | PASS |
| VC-6 (cost) | 200 runs of `true`: 3.44, 3.87, 3.31 s; 20 runs of a copy of `ksh` (809840 bytes) from an image: 0.37, 0.38, 0.60 s (cached after the first) | 200 runs of `true`: 2.90, 2.94, 3.09 s; 20 runs of the copy of `ksh`: 0.71, 0.61, 0.66 s (hashed every time) | PASS (recorded) |
| VC-7 (regression) | image's `vexec-test.sh`, `cells-test.sh`: all checks passed | all checks passed | PASS |
| VC-8 (beyond the cache) | `usage: prog string [suffix]` ran: the listed bytes, not the changed pages | `usage: prog string [suffix]` ran, as on the alpha | PASS (no hole found with this construction) |

**Cost.** Each run of `true` maps `ld.so` (347 KB) and `libc.so.104.0` (4.08 MB) as code, and both are checked. Hashed every time, at the rate the copy of `ksh` shows (809840 bytes in about 10 ms more per exec: 0.66 s against the alpha's 0.45 s, mean of three, for 20 runs), they would add about 11 s to 200 runs; the trial kernel took 2.90 to 3.09 s against the alpha's 3.31 to 3.87 s. So files on the root disk are still cached, and keying by the vnode costs nothing measurable. The price of (S) is paid only by files elsewhere: a `vnd` image, another disk, a file system that passes only because it is read-only.

## Not run, blocked
- **NFS, FUSE**: BLOCKED (no network device in the guest; no FUSE file system program in base). Under (S) such files are never cached.
- **Raw disk writes before securelevel 2**: NOT RUN (code in `rc` before `rc.securelevel` can load its own list anyway). Under (S) nothing is cached below securelevel 2, and a drop below 2 empties the cache (code; the drop itself was not tested, only `init` can lower it).
- **Removable media**: BLOCKED (physical).
- **Hits counted directly**: there is no counter of cache hits; that root-disk files are still cached is shown by the timings above, not by a counter.
- **A rebuilt release and image**: NOT RUN; the kernel was copied over `/bsd`.

## Rubric
- **Security**: closes the hole the audit names, and one more. A hit now means: the same vnode the kernel hashed, unchanged in identity, on storage that nothing can rewrite at securelevel 2. No field a file system reports, or an image's author writes, can make a hit. The writer test now also sees shared writable mappings (VC-4), which fooled the alpha with or without the cache. VC-8 found no way, with this construction, to make exec map bytes the hash did not read.
- **Soundness**: identity numbers change in `cache_purge()`, which `vclean()` and `getnewvnode()` call, so an entry cannot survive the reuse of its vnode; `v_id` is 32 bits and wraps only after 4 billion purges, and the attribute comparison still has to match then. The flag `UVM_VNODE_WRITEABLE` is set under the kernel lock when a writable shared mapping is made and cleared by `sync(2)` once the last such mapping is gone, or when the vnode is reclaimed, so a vnode can be refused for a while after its writable mapping went away (fails closed). The root-disk test compares driver and unit with `rootdev`; a system whose programs live on a second disk would have them hashed every time.
- **Fitness**: +93/−19 lines of patch 0101, mostly comments, all in `kern_pukara.c` and the patch header; no new interface, no tool change. The cost is zero on the image's layout (everything listed is on the root disk) and about 10 ms per exec per MB-sized program elsewhere in this guest.

## Rollback
The next trial (`r11k-vexec-lock`) is a new `mktrial` from `d48e75f`, with the alpha kernel in its image.
