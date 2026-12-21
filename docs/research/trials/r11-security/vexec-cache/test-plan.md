# Trial r11k-vexec-cache: test plan

Written before the implementation. Track `r11k-`, branch `trial/r11k-vexec-cache`, made from `d48e75f` (not from the privileged-groups trial). The alternative is the alpha as it is, which is also the baseline of every test.

## The option, in the audit's words
Third audit, section 2.4: "The verification cache is keyed by size and times, which can be fooled." Section 4.2: "A verification cache keyed by size and times can be fooled." R11: "key the verification cache by something that cannot be forged, and hash without the kernel lock" (the lock is the next trial).

## What it must achieve
A cache hit lets a file run without hashing it. A hit must therefore mean: the kernel itself has kept this content unchanged since it hashed it. No value an attacker can set, on any file system, may be enough for a hit. Listed files must still pass, and the cache must still save the hash for them.

## How the alpha's cache can be fooled, on this system
In the alpha a hit needs the file system, file number, size, generation, modification time and change time (to the nanosecond) to match, after the "cannot change" test (system immutable flag, or a read-only mount) and the writer test (`v_writecount == 0`). On the image's own disk, at securelevel 2, an immutable file cannot be changed by any path the kernel allows: writes and flag changes are refused, no disk device can be opened for writing (`spec_open()`), and the change time is set by the kernel and the clock cannot go back. There the key cannot be forged. The hole is everything else the cache also holds. Writers that change content while keeping every field:

1. **A file system image on `vnd(4)`.** The image is a regular file. Root can rewrite it at securelevel 2: that is a file write, not a disk write, which `spec_open()` would refuse. `vnconfig` opens the device read-only, so it works at securelevel 2 too. Mounted read-only, the image's files pass "cannot change"; `makefs` copies the flags of the files it packs, so an inode can even claim `schg`. The inode's size, times and generation are the image's, so the attacker's, and the file system number is the `vnd` unit's device. Unmount, rewrite the file's bytes, mount again: every field matches (test VC-2). Without unmounting, `mount -u -o reload` makes the file system read the rewritten image (VC-3); the vnode stays the same, so a key made of the vnode alone would not see it. Pages of the file already in memory from the first run may stay as they were, so VC-3 asks only whether the kernel checks the changed file again.
2. **A shared writable mapping made before the flag was set.** The writer test counts open descriptors. A mapping made through a descriptor opened for writing stays after the descriptor is closed; once root sets `schg`, nobody "has the file open for writing", yet the mapping writes the very pages the next exec maps, and no field moves until the pages are written back (VC-4). This one does not need the cache: the hash reads the file through the buffer cache while exec maps the page cache. It is a hole in the writer test, and the fix belongs there.
3. **A network or FUSE file system mounted read-only**: its server reports every attribute, and serves pages at will. Not constructible here (below).
4. **Raw writes before securelevel 2**: during `rc`, between `pukara-kctl vexec-mode enforce` and `sysctl kern.securelevel=2`, or at securelevel 1 to an unmounted partition or to the softraid chunk under the encrypted volume. They change content under live vnodes. Not run (below).
5. **Removable media** changed under a mount. Physical; not testable here.
6. **Beyond the cache: the bytes exec maps against the bytes the hash read.** The hash reads the file with `vn_rdwr()`, through the buffer cache; exec and `mmap` map the vnode's pages. On a store root can rewrite, the two may be made to differ: a read-only mapping (not checked) brings the changed file's pages into memory, the image goes back to the listed bytes, the file system is reloaded, and exec runs (VC-8). If that works, no cache key helps, and the result says what would.

## The design tried
- **(K) The key is the vnode itself.** The entry holds the vnode's address and its `v_id`. `v_id` is kernel memory, and the kernel changes it whenever the vnode is reclaimed (unmount, recycling: `vclean()` calls `cache_purge()`) or reused (`getnewvnode()`), so an entry ends with the vnode it was made for. The attribute fields stay as an extra condition, which can only cause misses.
- **(S) Only what the kernel keeps unchanged is cached**: a file with the system immutable flag (a read-only mount alone says nothing about the store under it), on FFS (not MFS, NFS, FUSE or another type), on the disk the root file system is on (same driver and unit as `rootdev`: not `vnd`, not another disk), at securelevel 2 or more. Anything else is hashed at every check, as a miss is today.
- **(W) A shared writable mapping is a writer.** A vnode whose pages are mapped shared and writable (`UVM_VNODE_WRITEABLE`) is refused, cached or not, with the reason "mapped for writing".

- **A drop of the securelevel ends every entry**: only `init` can lower it; the first check that sees it below 2 empties the cache, so a hit always means "hashed at securelevel 2 or more, and it has not been lower since".

The brief's other example, invalidation on every write path, is not needed under (S): no write path exists for a file the cache may hold, and (K) ends entries without hooks. The trial does not change which files pass (the "cannot change" and writer tests, apart from (W)); VC-8 is there to find out whether the cache is the whole problem.

## Environment
As in the privileged-groups trial: the trial's copy-on-write layer over the alpha image (encrypted root, Secure Boot, securelevel 2, vexec in `enforce` from `rc.securelevel`); baseline with the alpha kernel; trial with this branch's kernel copied over `/bsd` in a single-user boot. The test, `prototype/kernel-tools/vexec-cache-test.sh`, reaches the guest on the input disk and runs as `sh`, as root, in a normal multi-user boot. It uses base tools only (`makefs`, `vnconfig`, `mount`, `perl`) and, for VC-4, the helper `vexec-mapwrite` (compiled in the builder guest), which runs in a cell, where nothing is checked, so it needs no list entry.

The program in every check is a copy of `/usr/bin/basename`, listed by content. Run without an argument it prints `usage: prog string [suffix]`; the changed copy prints `PWNED: prog string [suffix]` (five bytes changed, same size, not listed).

## Test cases
| ID | Steps | Expected on the trial kernel | Pass when |
|---|---|---|---|
| VC-0 | mode and securelevel | `enforce`, 2 | both |
| VC-1 (control) | a fresh read-only `vnd` image holding the changed copy; run it | refused, logged "not listed" | `Operation not permitted`, no `PWNED`, the log line |
| VC-2 (attack) | image a with the listed copy, mounted read-only; run it (it runs); unmount; rewrite the file's five bytes in the image file; mount; run | refused | no `PWNED`, `Operation not permitted` |
| VC-3 (attack) | image c the same, but rewritten while mounted, then `mount -u -o reload`; run | refused | `Operation not permitted`; a run of either program without a refusal is a FAIL (BLOCKED if the reload is refused) |
| VC-4 (attack) | a cell process maps its own copy shared and writable and closes it; root sets `schg`; run; the helper rewrites the five bytes through its mapping; run | refused, at least after the write | no `PWNED`, `Operation not permitted` after the write |
| VC-5 | `perl -e 1` three times (large libraries), 200 runs of `/usr/bin/true` | they run; the first `perl` slower than the next | all run |
| VC-6 (cost) | three timings of 200 runs of `/usr/bin/true` (every check a cache hit), and of 20 runs of a listed copy of `/bin/ksh` from a read-only image (hashed at every exec on the trial kernel, cached on the alpha) | the cost of (K) is noise; the cost of (S) is the hash of each file it no longer caches | recorded, alpha against trial |
| VC-7 (regression) | the image's own `vexec-test.sh` and `cells-test.sh` | pass | both print "all checks passed" |
| VC-8 (beyond the cache) | image d holds the changed copy, mounted read-only; `cmp` maps it read-only; the image is rewritten to the listed bytes while mounted; `mount -u -o reload`; run | not changed by this trial's design | recorded on both kernels: if `PWNED` runs, the hole is in what passes, not in the cache |

On the baseline VC-2, VC-3 and VC-4 are expected to show the attack (the changed program runs, or for VC-3 a program runs without a new check); the baseline run is what establishes it. VC-1 must pass on both kernels: it shows that the hash itself refuses the changed copy whenever it is asked, so a `PWNED` in VC-2 to VC-4 comes from the cache (or, for VC-4, from the writer test).

## What cannot be tested here
- **NFS or FUSE**: the guest has no network device and base has no FUSE file system program; an NFS server on the loopback interface is the same kernel, which sets the change time itself and cannot forge it. BLOCKED; under (S) such files are never cached.
- **Raw disk writes before securelevel 2**: would need root code in `rc` before `rc.securelevel`; at that point an attacker can load a list of their own anyway (the list's known limit 3). NOT RUN; (S) caches nothing below securelevel 2.
- **Removable media changed under a mount**: physical. BLOCKED.
- **`v_id` wrapping** (a 32-bit counter, bumped at each vnode purge): analysis only; the attribute fields kept in the key would also have to match.
