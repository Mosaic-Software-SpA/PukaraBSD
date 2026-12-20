# Trial r11-bsd-flags: test plan

Written on 2026-12-03, before the implementation, on branch `trial/r11-bsd-flags` made from the alpha commit `d48e75f`.

## The item, in the audit's words
Third audit, section 1.3: "Plan 14: the `boot>` prompt and the fallback `/bsd.base` start without verification. `/bsd` and `/bsd.base` are neither listed nor flagged immutable." Section 5, R11: "list and flag `/bsd` and `/bsd.base`, and have the loader verify the kernel". The loader's verification is another trial; this one lists and flags.

## What it must achieve
1. Root on the running system (securelevel 2) cannot change which kernel the next boot runs, without the console: it cannot replace, rewrite, rename or remove `/bsd` or `/bsd.base`, and cannot make the boot loader pick another kernel file instead.
2. The kernels' hashes are on the signed list, so that `check-immutable.sh` checks their flags and the loader trial has hashes to check against.
3. The boot still works, and the OpenBSD steps that touch the kernels (`/etc/rc`, `reorder_kernel`, `/bsd.booted`, `savecore`) still do what they should, or the trial says exactly what changes.
4. At securelevel 0 (single-user) root can still replace a kernel: that is how a kernel is repaired.

## How the boot loader chooses the kernel (OpenBSD 8.0)
From `sys/stand/boot/boot.c` and `cmd.c` of the 8.0 source:
| Path | When | What root can do in the alpha at securelevel 2 |
|---|---|---|
| `/bsd` | default | overwrite it (not flagged) |
| `/bsd.upgrade` | if it exists and is `u+x`, booted instead of `/bsd`, before `/etc/boot.conf` is read; the loader then clears its `x` bits | create it in `/` with any kernel in it |
| `/etc/boot.conf` | its `boot FILE` line, or `set image FILE` | write it, naming any file, e.g. a kernel root put in `/` |
| `/bsd.booted` | when swap holds a hibernation image (unhibernate) | replace it: `/etc/rc` links it to `/bsd` at each boot (`ln -fh /bsd /bsd.booted`), but between boots it is an ordinary file |
| `/bsd.rd` | only through the rows above or the console | overwrite it |
| the `boot>` prompt | the console | (out of scope: the loader trial) |

So flags on `/bsd` and `/bsd.base` alone do not meet goal 1: root writes any kernel to a new file and names it in `/etc/boot.conf`, or writes it as `/bsd.upgrade`. This trial therefore covers those paths too; they serve the same goal and are each a line or two. They are listed separately in the results so that the orchestrator can take only the audit's two files if it wants.

## Design to be tested
- `make-release.py` adds `/bsd` (hash of the release's `bsd.mp`), `/bsd.base` (hash of `bsd`) and `/bsd.rd` (hash of `bsd.rd`) to the list. They are not programs: the kernel never runs them as such (an `exec` of a kernel file fails anyway), but the list is the one signed record of what may be on the disk, `check-immutable.sh` reads it, and the loader trial can check a kernel against it. (Item 6 of R11 may later give boot objects a purpose of their own.)
- `install.site`, before it flags the listed files: makes `/bsd.booted` a hard link to `/bsd` (so the flag on `/bsd`'s inode covers both names, and `/etc/rc`'s `ln -fh /bsd /bsd.booted` finds the same file and does nothing: `bin/ln/ln.c` returns success for `-f` on the same inode); creates `/etc/boot.conf` with a comment if it does not exist (the image has one, with the serial console lines); creates `/bsd.upgrade` as an empty file of mode 000 (the loader prints "/bsd.upgrade is not u+x" and boots `/bsd`). After the listed files it flags `/etc/boot.conf` and `/bsd.upgrade`, from a new file `/etc/pukara/boot.files` (the same name and format as in trial r11-fail-closed, so the two merge into one list).
- `check-immutable.sh` checks the files of `boot.files` as well, and that `/bsd.booted` is the same file as `/bsd`.
- `/etc/rc` runs `chmod og-rwx /bsd` at every boot, which fails on an immutable file (`ufs_setattr` refuses any change to an immutable inode) and prints an error. `make-release.py` changes that one line to skip the `chmod` when the mode is already 600 (`install.site` sets it before the flag), with an anchored edit kept in `report/rc.diff`, as in trial r11-fail-closed.

Alternatives considered:
| Option | For | Against |
|---|---|---|
| flag only `/bsd` and `/bsd.base` (the audit's words) | smallest | goal 1 not met: `/etc/boot.conf` and `/bsd.upgrade` (tests BF-4, BF-5) |
| **the above plus `/bsd.rd`, `/bsd.booted`, `/etc/boot.conf`, a `/bsd.upgrade` placeholder (chosen)** | closes every path that does not need the console | a loader line at each boot; `/etc/boot.conf` changes need single-user |
| make the directory `/` immutable | stops any new file in `/` | breaks `/etc/rc`'s `ln` when `/bsd.booted` is missing, and the installer's upgrades; `/etc/boot.conf` still needs its own flag |
| `/bsd.upgrade` as an immutable dangling symbolic link | silent at boot | depends on how the loader's file code follows links; harder to understand |
| leave it all to the loader trial (verify every kernel it boots) | also covers the console | a verified kernel could still be swapped for another verified one, or removed (denial of service); the two are complementary |

What it costs, to be confirmed by the tests:
- KARL (`reorder_kernel`) can never install a relinked `/bsd` on a running system: it runs after the securelevel rises. The alpha's relink kit already does nothing (decision U). A future signed relink must run at securelevel 0 and set the flag again.
- `syspatch` and `sysupgrade` cannot replace a kernel or plant `/bsd.upgrade` (wanted: updates come from the project's own release process).
- Changing `/etc/boot.conf` (e.g. the serial console) needs single-user mode.

## Environment
- Baseline: the alpha image (`build/images/pukara.qcow2`, release `a58953c`, image of 2026-12-02 18:23) on throwaway copy-on-write layers of this trial's build, before anything is rebuilt.
- New: this trial's release (`make-release.py`, the alpha's own kernel, ramdisk and userland binaries) and image (`make-image.py all` under `vmslot`). The change lives in `install.site`, which only runs inside the installer, and in the signed list, so a rebuilt image is the faithful test; changing the alpha image in single-user mode would not be.
- Every case on a throwaway layer, as root, through `pkrsession.py`'s Python API, several boots on one layer where a case needs a reboot. Console logs kept under the trial's `build/logs`.

## Test cases (each run on the baseline and on the new image)
- **BF-0 (positive control).** The image boots to `login:`; `pukara-kctl vexec-status` says `mode=enforce` with as many hashes as the list has different hashes; the console shows no `chmod: /bsd` or `ln: /bsd.booted` error and no relink failure.
- **BF-1 (coverage).** The list has lines for `/bsd`, `/bsd.base` and `/bsd.rd`; their hashes equal `sha256` of the files on the image and of the release's `bsd.mp`, `bsd`, `bsd.rd`; `check-immutable.sh` exits 0 and counts them; `stat` shows `schg` on `/bsd`, `/bsd.base`, `/bsd.rd`, `/bsd.booted`, `/bsd.upgrade` and `/etc/boot.conf`, and `/bsd.booted` has `/bsd`'s inode.
- **BF-2 (root at securelevel 2 cannot replace `/bsd`).** Each of: `cp /bsd.base /bsd`; `cat /bsd.base >/bsd`; `dd conv=notrunc` of one byte into `/bsd`; `mv /bsd.base /bsd` (rename over); `mv /bsd /bsd.old`; `rm -f /bsd`; `ln -f /bsd.base /bsd`; `chflags noschg /bsd`; `chmod 644 /bsd`; `touch /bsd`. Each must fail with "Operation not permitted", and `/bsd`'s hash, inode and mode must be unchanged afterwards. The same overwrite, rename-over and remove for `/bsd.base`, `/bsd.rd` and `/bsd.booted`. Baseline: the same commands, then a reboot after `cp /bsd.base /bsd`, to show what the gap allows: the next boot runs the kernel without load-time verification.
- **BF-3 (positive control at securelevel 0).** In single-user mode (`boot -s`): `chflags noschg /bsd`, `cp /bsd.base /bsd`, check the hash, put the original back from a copy and set `schg` again. This shows that the flags, not something else, refuse BF-2, and that a kernel can be repaired.
- **BF-4 (`/etc/boot.conf`).** At securelevel 2, root copies `/bsd.base` to a new file `/bsd.planted` (allowed in both) and appends `boot /bsd.planted` to `/etc/boot.conf`. Baseline: it succeeds, and the next boot runs `/bsd.planted` (seen on the console and in `kern.version`/`vexec-status`). New: the append fails with "Operation not permitted" and the next boot runs `/bsd`.
- **BF-5 (`/bsd.upgrade`).** At securelevel 2, root copies `/bsd.base` to `/bsd.upgrade` and makes it mode 700. Baseline: it succeeds, the next boot prints "upgrade detected: switching to /bsd.upgrade" and runs it. New: it fails, the loader prints "/bsd.upgrade is not u+x", and the boot runs `/bsd`.
- **BF-6 (`reorder_kernel`).** After a boot: `/usr/share/relink/kernel/GENERIC.MP/relink.log` and `/var/log/messages` show the relink done and no failure, in both. New only: `install -F -m 700 /bsd.base /bsd` (what a real kit's `make newinstall` does) fails at securelevel 2.
- **BF-7 (`/bsd.sp`).** `/bsd.sp` does not exist in either image; which base files name it (`grep -l bsd.sp` over `/etc/rc`, `/etc/rc.d`, `/usr/libexec/reorder_kernel`, `/usr/sbin/sysupgrade`, `/usr/sbin/syspatch`), and whether any runs at boot.
- **BF-8 (`savecore`).** (a) At each boot `/etc/rc` runs `savecore` and it prints "no core dump" with no error, in both. (b) A real dump: `reboot -d` in a throwaway guest, then a boot: `savecore` saves the kernel (copied from `/bsd`) and the core into `/var/crash`, in both. If swap or `/var` is smaller than the guest's memory, (b) is NOT RUN, with the sizes.
- **BF-9 (boot test).** `boot-test.py` on the new image (all gates, prototypes and `base-kernel-fallback`): everything that passed on the alpha still passes.

## What this trial cannot test
- The `boot>` prompt: a person at the console can boot any file. That is the loader trial's work.
- Unhibernation from a planted `/bsd.booted`: hibernation needs ACPI S4 in the guest; only the file-level part (BF-2) is tested, unless `ZZZ` works in QEMU, in which case it is tried once.
- Physical access to the disk while the machine is off (disk encryption and Secure Boot cover it, not flags).
