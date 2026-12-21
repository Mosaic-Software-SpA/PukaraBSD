# Load-time verification list

Draft written during the alpha pass on 2026-12-02 and revised the same day for the kernel prototype as its review changed it; revised on 2026-12-10 for stage 1 (decisions CJ, CK, CM, CV), with the sources as of commit `d7f87cb`; not yet reviewed under decision Z. It describes what the prototype does, what the alpha took by default, and what the design still needs.

## Purpose
Decision AO names "the load-time verification list" as one of six interfaces to specify. Decision K (revised) puts a kernel check in tier 1: a file is executed or loaded as code only if its hash is in the release-signed list, or in the machine-signed record for files made on the machine (plan 21). This draft says how the alpha makes the list, how it reaches the kernel, what the kernel checks and when, what it deliberately does not check, and the known limits.

## Scope
In scope: `/etc/pukara/vexec.manifest` and its signature, made by `scripts/alpha/make-release.py`; `scripts/alpha/site/install.site`, which makes every listed file immutable, and the gate `check-immutable.sh`; `scripts/alpha/site/etc/pukara/rc.vexec`, which loads the list at boot, and the changes `make-release.py` makes to `/etc/rc` to run it; `scripts/alpha/site/etc/pukara/boot.files`; `vexec-add` and `vexec-status` in `prototype/kernel-tools/pukara-kctl.c`; the kernel side in `patches/prototype/0101-cells-and-load-time-verification.patch` after its review fixes (commit `8e219d7`); and `vexec-test.sh` as of commit `d48b5b1`. The stage 1 revision follows all of these, and `vexec-cache-test.sh`, as of commit `d7f87cb`. The kernel booted on 2026-12-02 in the builder guest at securelevel 1, and the tests passed on it (commits `501860c`, `d48b5b1`; see the end of "Rules"). The alpha image now runs at securelevel 2. Where a rule has no test, this draft describes the code only.

Out of scope: the release manifest ([signed-manifest.md](signed-manifest.md)); the cell rules ([cell-interface.md](cell-interface.md)), which share the sysctl node; the machine-signed record (decisions U, BA, BW), which does not exist yet; package lists (decision BS), which do not exist yet.

## Terms
- **List.** The text file `/etc/pukara/vexec.manifest`.
- **Entry.** One line of the list: a path and a SHA-256 hash. The kernel keeps only the hash.
- **Table.** The kernel's set of hashes.
- **Mode.** `off`, `report` or `enforce` (0, 1, 2).
- **Host context.** Processes with cell number 0. **In a cell:** any other number.
- **Cannot change.** The file has the system immutable flag (`SF_IMMUTABLE`, set by `chflags schg`), or its file system is mounted read-only.
- **Passes.** A regular file passes if its hash is in the table, it cannot change, and nobody has it open, or mapped shared, for writing.
- **Check.** `vexec_check()` in `sys/kern/kern_pukara.c`.

## How the list is made
`make-release.py` reads the OpenBSD sets `base80.tgz` and `man80.tgz`, the `etc.tgz` inside `base80.tgz` (`/var/sysmerge/etc.tgz`, which the installer unpacks on a new install), and the site set:
1. A file is listed if it has any execute bit or is an ELF program or shared object (`ET_EXEC`, `ET_DYN`), whatever its name and mode. Object files and archives are not.
2. A hard link is listed under its own name with its target's hash, so `/bin/sh` and `/bin/ksh` both appear. Symbolic links and directories are not listed; any other member type stops the script.
3. A site file replaces an OpenBSD file at the same path.
4. The path is `/` and the member name without its leading `./`. The script stops at a path with an empty, `.` or `..` component, a control character (below 0x20, or 0x7F), or invalid UTF-8.
5. The hash is SHA-256 of the file's bytes.
6. Boot code under `/usr/mdec/` has execute bits and is listed, although the system never runs it.
7. The script stops if more than 65,536 files would be listed.

### Format
1. UTF-8 (ASCII for every path in OpenBSD's sets), LF line endings, no header, comments or blank lines; the last line ends with LF.
2. Each line is `SHA256 (` PATH `) = ` HEX LF, HEX being 64 lowercase hexadecimal digits: the release manifest's line format.
3. Lines are sorted by PATH in code-point order. Each PATH appears once; a HEX may appear on several lines.
4. PATH may contain `)` or ` = `. The kernel never sees PATH, and `install.site` and `check-immutable.sh` anchor their pattern at the hash, but a reader that splits on the first `)` would misread such a line.

### Signature
`signify -S -s pukara-test-release.sec -m vexec.manifest -x vexec.manifest.sig`: a detached signature (an untrusted comment line, then Base64 of `Ed`, the 8-byte key number and the 64-byte Ed25519 signature) over the list's bytes only, by the test key that also signs the release manifest. The list and its signature come from `site80.tgz`, so at install time the release manifest covers them as well.

### Immutable flags
`install.site` runs once, as the installer's last step, chrooted into the new system. Its own last step runs `chflags schg` on every listed path that is a regular file and not a symbolic link; hard links share the flag. A failure is printed and counted, not fatal; a missing path is skipped. The boot test's gate `check-immutable.sh` checks that every listed path exists and has `SF_IMMUTABLE` (the user flag `uchg` is not enough). Root cannot clear the flag at securelevel 1 or above (the image runs at 2) (finding 5), so while the system runs a listed file cannot be written, renamed or removed; in single-user mode `init` sets securelevel 0 and it can (finding 4). The list, its signature, the key and `vexec.mode` have no execute bit, so they are neither listed nor flagged.

## How the list reaches the kernel
`make-release.py` changes OpenBSD's `/etc/rc` (`patch_rc`): right after the local file systems are mounted and the root file system is made writable (`mount -uw /`), before any network, daemon or other configuration step, it runs `sh /etc/pukara/rc.vexec`. If that file is missing or exits non-zero, `/etc/rc` prints "LOAD-TIME VERIFICATION IS NOT IN FORCE" and exits 1, and `init` starts the single-user shell at securelevel 0; the boot never reaches multi-user without the list (decision CM). Otherwise `/etc/rc` runs `savecore` and `acpidump` (which need securelevel 0), raises the securelevel to 1, and stops the same way if it did not rise. Later, just before OpenBSD would raise the securelevel itself, `/etc/rc` runs `sh /etc/rc.securelevel`, which no longer loads the list and runs `sysctl kern.securelevel=2` (it prints a line if that fails and the boot goes on). The alpha therefore runs at 2. `rc.vexec` runs only static programs until the table is closed (`/bin`, `/sbin` and `pukara-kctl`, linked statically for this). It:
1. stops if `/usr/pukara/bin/pukara-kctl` is not executable, or if `pukara-kctl vexec-status` fails (`bsd.base`, or a stock kernel);
2. stops unless `vexec-status` reports mode `off` and no hashes: nothing may have filled the table or raised the mode before it;
3. stops if `/etc/pukara/vexec.mode` holds neither `report` nor `enforce` (`make-release.py` writes `enforce` unless given another `--vexec-mode`);
4. runs `pukara-kctl vexec-add /etc/pukara/vexec.manifest`, then `pukara-kctl vexec-mode MODE`, and stops if either fails;
5. removes `/var/run/ld.so.hints`, then, in either mode, runs `signify -V -q -p /etc/signify/pukara-test-release.pub -x vexec.manifest.sig -m vexec.manifest` (dynamically linked, so it runs only once the table is closed), and on failure stops with "THE VERIFICATION LIST DOES NOT VERIFY";
6. stops unless the kernel then holds exactly as many hashes as the list has different hashes, in the chosen mode;
7. runs `sh /etc/pukara/rc.etc check`, which checks every file in `/etc` against a signed table, and stops if it fails (decision CV; see [plan 21](../plans/21-logging-audit-integrity.md)).

"Stops" means it prints the reason and exits 1, so the boot stops as above. Every line it prints starts with `pukara: ` or `pukara-kctl: `.

### `pukara-kctl vexec-add`
1. Reads the file line by line; an empty line is skipped, and a last line without LF is accepted.
2. Every other line must start with `SHA256 (`, have `) = ` before its last `=`, and end in exactly 64 characters from `0-9a-f`. Anything else, upper-case hex and a CR included, stops the program before anything is loaded. The path is not read.
3. More than 65,536 lines, or none, is an error.
4. The hashes go to the kernel 1,024 (32 KiB) per `sysctl` call. If the kernel refuses a batch, the program stops; earlier batches stay loaded.
5. `rc.vexec` loads the list before `signify` checks it, so a list that does not verify has already been loaded and enforced when the boot stops. The list and its signature are immutable (`boot.files`), so the bytes checked are the bytes loaded unless the flag was cleared at securelevel 0.

`vexec-status` prints `mode=MODE hashes=N refused=N`, the count read back as unsigned; `vexec-mode` prints the same after the change.

## The kernel interface
`sysctl` node `kern.pukara` (`CTL_KERN`, 92). A write needs user ID 0 outside every cell: `sys_sysctl()` asks `suser()` for every write, `suser()` fails in a cell, and `pukara_privileged()` tests both again. A pledged process that reads the node is killed, or gets `ENOSYS` if it pledged `error` ([cell-interface.md](cell-interface.md)).

| Name | Number | Type | Behaviour |
|---|---|---|---|
| `KERN_PUKARA_VEXEC_ADD` | 5 | write only | n × 32 bytes, each a SHA-256; 32 to 65,536 bytes, a multiple of 32, else `EINVAL` |
| `KERN_PUKARA_VEXEC_MODE` | 6 | int | read: the mode; write: a higher mode only, logged as `vexec: mode M, N hashes listed` |
| `KERN_PUKARA_VEXEC_COUNT` | 7 | int, read only | hashes in the table |
| `KERN_PUKARA_VEXEC_DENIED` | 8 | unsigned, read only | refusals, or in `report` the files that would have been refused; stops at 4,294,967,295; read as an int of the same size |
| `KERN_PUKARA_VEXEC_HASHED` | 10 | unsigned, read only | files hashed in full since boot; a file whose result is remembered in the cache is not hashed again; wraps (decision GN) |

`pukara_init()` allocates the table at every boot, with `malloc`, whatever the mode will be: 131,072 slots of 32 bytes (4 MiB), open addressing with linear probing from the first four bytes of the hash, all zeros meaning empty, for at most 65,536 distinct hashes (`PUKARA_VEXEC_MAXHASHES`); beside it, a cache of 1,024 entries, allocated the same way. Hashes are added only while the mode is `off`: raising the mode closes the table until reboot.

## What is checked, and when
The check runs only for a host process that is not a kernel process, while the mode is `report` or `enforce`, at four places:
1. `check_exec()`: every `execve`, after OpenBSD's own tests (a regular file, no `noexec` mount, an execute bit), except an exec that enters a cell. For a `#!` script it covers the script and then, through the second `check_exec()` call that `exec_script` makes, its interpreter.
2. `elf_load_file()`: the ELF interpreter (`ld.so`) of a dynamic program, in `exec_elf_fixup()`, after exec's point of no return: a refusal kills the process with `SIGABRT` instead of failing `execve`. The interpreter of an exec that enters a cell is not checked, because the process is in the cell by then.
3. `sys_mmap()`: a file or device mapped with `PROT_EXEC`, as `ld.so` maps every shared library. The descriptor must be open for reading, so that nothing is hashed for one that may not read; otherwise the call fails with `EACCES`, in `report` as in `enforce`, unlogged and uncounted. A device is refused as not a regular file. `/dev/zero` is not checked: OpenBSD turns it into anonymous memory first.
4. `sys_mmap()` again: in `enforce` only, a file or device mapped without `PROT_EXEC` loses `PROT_EXEC` from its maximum protection, so `mprotect(2)` cannot make it code later (`EACCES`).

The check: a vnode that is not a regular file is refused ("not a regular file"). Otherwise the vnode is locked and its attributes read ("cannot be read for hashing" if that fails). A file without the system immutable flag, on a file system not mounted read-only, is refused ("not immutable"), and so is a file anyone has open for writing ("open for writing"); and so is a file someone has mapped shared and writable ("mapped for writing"; such a mapping is not counted as a writer once its descriptor is closed); these three tests come before the cache, at every check. If the securelevel is below 2, the whole cache is emptied. A result is cached only if the kernel itself keeps the file unchanged: the system immutable flag, at securelevel 2 or more, on FFS on the disk the root file system is on; a file that passes only by a read-only mount, a `vnd` image, another disk, MFS, NFS or FUSE is hashed at every check. A cache entry for the same vnode with the same identity number (`v_id`, which changes when the vnode is reclaimed or reused), whose file system, file number, size, generation, modification time and change time (to the nanosecond) also match, allows the file. A file larger than 1 GiB (`PUKARA_VEXEC_MAXFILE`) is refused ("too large to hash", error 27, `EFBIG`). Otherwise the whole file is hashed, in 64 KiB reads with the vnode locked across the whole file; each piece is hashed with the kernel lock released and the processor yielded if the scheduler asks (decision CK); a read error or a file that shrinks is refused ("cannot be read for hashing"). A listed hash allows the file and, if it may be cached, fills its cache slot (file number modulo 1,024); any other is refused ("not listed"). Only a file that passed is cached.

A refused file fails with `EPERM` in `enforce` and is allowed in `report`. Either way the counter rises and the kernel logs, at most ten lines a second:

`vexec: refused|would refuse WHAT of NAME by COMMAND[PID] uid UID: REASON[, sha256 HEX][, error N]`

WHAT is `exec`, `interpreter` or `mmap`. NAME is the path given to `execve` or written on a `#!` line, the interpreter's path, or `?` for a mapping, which has no name. COMMAND, PID and the effective UID are the calling process's; for an interpreter, COMMAND is already the new program. The hash appears with "not listed" only. Bytes of NAME and COMMAND outside 0x20 to 0x7E are shown as `?`. Lines over the rate are counted, and the next line printed is preceded by `vexec: N lines not logged`.

## Rules
Each is a testable statement about the prototype.
1. The mode starts at `off` at every boot.
2. A write to the mode that is not higher than the current mode, or is above 2, fails with `EINVAL` and changes nothing.
3. Raising the mode with an empty table fails with `ENOENT`.
4. Once the mode is not `off`, every write to `KERN_PUKARA_VEXEC_ADD` of a valid length fails with `EPERM`; the table never changes again before reboot.
5. A hash of 32 zero bytes is refused with `EINVAL`; a hash already present is accepted and not counted twice.
6. The 65,537th distinct hash fails with `ENOSPC`; hashes earlier in the same write stay in the table.
7. In `enforce`, a host process can execute, use as ELF interpreter, or map with `PROT_EXEC` only a file that passes. Anything else fails with `EPERM`, except a refused interpreter, which kills the process (`SIGABRT`).
8. In `enforce`, a device cannot be mapped with `PROT_EXEC` (`EPERM`). An exec of anything but a regular file fails earlier, in OpenBSD's own test (`EACCES`).
9. A mapping with `PROT_EXEC` through a descriptor not open for reading fails with `EACCES` in both modes, unlogged and uncounted.
10. In `enforce`, a file or device mapped without `PROT_EXEC` never gets it through `mprotect` (`EACCES`), listed or not.
11. What runs is chosen by content, not by path: a file that passes runs from any path, `/tmp` included; an exact copy of a listed program that can change does not.
12. A file refused once is refused again; a refusal is never cached. A result is cached only for a file with the system immutable flag, on FFS on the root file system's disk, at securelevel 2 or more; a cache entry is used only for the same vnode with the same identity number, and the cache is emptied once the securelevel is below 2.
13. The immutability, writer and shared-writable-mapping tests are made at every check, cached or not: a file that can change again, that someone opens for writing, or that is mapped shared and writable, is refused from its next check on, and passes again once it cannot change and is closed. The mark of a shared writable mapping (`UVM_VNODE_WRITEABLE`) is the virtual memory system's and can outlast the mapping; when it goes is not looked into here. The test asks only that the changed file is still refused once the writer is gone, whichever reason the kernel gives.
14. In `report`, nothing is refused but by rule 9. Each file that `enforce` would refuse at the first three places is counted and logged; an `mprotect` that `enforce` would have prevented is neither refused nor reported.
15. In a cell nothing is checked: not the exec that enters it, nor its interpreter, nor anything run or mapped there.
16. The counter never wraps, and at most ten refusal lines a second reach the log.

`vexec-test.sh`, in `enforce` mode only, checks rules 4, 7 (not for an interpreter), 10 to 12, the writer half of 13, and 15 for the exec that enters a cell. Each refusal is checked by its outcome: `EPERM`, the count up by exactly one, and the log line with its reason ("not immutable", "not listed" or "open for writing"); each `mprotect` refusal by `EACCES` with the count unchanged, against the same call allowed in a cell; and the count's rise over the whole test must equal the refusals checked. Its 21 checks passed on 2026-12-03; the 23 of the version before (which checked an absolute count, and the log for three refusals only) passed twice in one boot on 2026-12-02. By hand, an unlisted copy of `/bin/echo` ran in `report` and was logged as "would refuse", and dynamically linked programs ran in `enforce`. `vexec-cache-test.sh` (decisions CJ and CK), at securelevel 2 in `enforce`, checks that a file that passed once does not pass after its bytes changed through three writers the kernel does not see as writes to the file: the store of a read-only file system rewritten while it is unmounted; the same while it is mounted, then a reload; and a shared writable mapping made before the file became immutable. Each is checked by `EPERM`, the count up by exactly one and the log line, beside a control that runs. It also checks that a file of many pieces, hashed with the kernel lock released, still gets the right hash: the refusal of an unlisted file of zeros names its SHA-256, alone and with two attempts at once, while listed programs run beside it; how long other processes wait is measured, not checked. The boot test's `vexec` step runs it after `vexec-test.sh`, and its `base-kernel-fallback` step expects a boot with `/bsd.base` to stop in single-user mode. Nothing else above has a test.

## Errors and what happens
| Error | What happens |
|---|---|
| the table was filled or the mode raised before `rc.vexec` | a message; the boot stops in single-user mode |
| the list's signature fails | a message; the list is already loaded and enforced; the boot stops in single-user mode |
| a malformed line, or more than 65,536 lines | `pukara-kctl` stops; nothing loaded; mode stays `off`; the table stays open; the boot stops in single-user mode |
| the kernel refuses a batch | earlier batches, and the part of that batch before the bad hash, stay; mode stays `off`; the table stays open; the boot stops in single-user mode |
| `vexec.mode` is missing or says `off` | nothing loaded; the boot stops in single-user mode |
| no `kern.pukara` (`bsd.base`) | a message; the boot stops in single-user mode |
| the kernel holds a different number of hashes than the list, or the check of `/etc` fails | a message; the boot stops in single-user mode |
| `install.site` cannot flag a listed file | a message and a count; the install goes on; `check-immutable.sh` fails; in `enforce` the file is refused as "not immutable" |
| a file is not immutable, is open for writing, cannot be read, is too large or shrinks while hashed | refused in `enforce`; logged and counted in both modes |
| a program's interpreter is refused | the process is killed with `SIGABRT`; `execve` does not return |

Every failure in `rc.vexec` stops the boot in the single-user shell at securelevel 0 (decision CM); leaving that shell runs `/etc/rc` again. In that shell the table may still be open, and root can fill it and raise the mode by hand. The boot test's `base-kernel-fallback` step checks the stop for `/bsd.base`; the step `etc-fail-closed` checks it for a changed file of `/etc`; no other failure here has a test.

## What is deliberately not checked
- Code inside a cell, and the exec that enters one: the cell is their boundary (plan 21; decision S).
- Kernel processes (`PS_SYSTEM`).
- What an interpreter reads: `sh file`, sourced files, `perl file`, commands on a command line or standard input. Stage 1 of decision BR adds a check of listed files when they are opened and the query "would this file be allowed to execute"; the prototype has neither.
- Code a process makes itself within OpenBSD's W^X rules: anonymous memory made executable, or private pages of a mapping that passed, once written. The patch header also leaves out `mprotect` of programs marked `wxneeded` on other architectures; the amd64 base system has none.
- The kernels, `bsd.rd`, the boot loader, and firmware (finding 12).
- Data and configuration files that yield commands or authority (finding 10).

## Known limits
1. **The hash is taken at open, not at page-in**, and pages are read from the file later. Passing only files that cannot change and that nobody has open for writing narrows this (question 4), but the kernel still does not see: content written to the raw disk (at securelevel 1, OpenBSD refuses writes only to the raw device of a mounted file system; at 2, where the alpha runs, to every disk device, mounted or not, so this route is closed for disks after boot, but not before `rc.securelevel` has run); a remount read-write of a file system whose files passed because it was read-only; the store of a read-only file system (a `vnd` image's file) rewritten underneath it (such a file is never cached and is hashed again at every check, but a page read in after the check can hold the new bytes); a read-only remote or FUSE mount, whose server can serve other content at page-in (decision H).
2. **The cache trusts the kernel's own protection.** An entry is made only for an immutable file on FFS on the root file system's disk at securelevel 2, where no write, flag change or raw disk write is allowed, and is used only for the same vnode; it would be wrong only if one of those protections failed.
3. **The list arrives early, but not first.** `init`, `/etc/rc` up to the mounts (with the `rc.conf`, `rc.conf.local` and `rc.subr` it reads) and the file system checks and mounts run unchecked before `rc.vexec`. Those files are immutable (`boot.files`). If anything filled the table or raised the mode first, `rc.vexec` stops the boot. Until the securelevel rises to 1, just after `rc.vexec`, root can clear immutable flags.
4. **The list, its signature, the key and the mode file are read from the disk they protect.** None is listed, but all four, and the other files that decide the boot (`boot.files`), are made immutable by `install.site` and checked by `check-immutable.sh`, so root cannot replace them while the system runs above securelevel 0. `vexec.mode` is not covered by the list's signature; since decision CV the signed table of `/etc` lists it by content, and `rc.etc` stops the boot if it differs, but only after `rc.vexec` has read and used it. In single-user mode, at securelevel 0, root can clear the flags and replace all four for the next boot.
5. **Interpreters.** A listed shell runs any file it is given (`vexec-test.sh` shows it). The process flag of decisions BR and BX, which would make a shell refuse an unlisted file, does not exist.
6. **Relinked files** have hashes no release list holds. The alpha turns relinking off (`library_aslr=NO`, a kernel relink kit that does nothing, and `install.site` removing the other kits), which the alpha plan records as a departure from decisions U, BA and BW.
7. **Updates.** A listed file cannot be replaced while the system runs above securelevel 0, and a changed one would be refused until a new list is loaded at the next boot: finding 5 applies to the alpha as it is.
8. **`ld.so` is refused late**, after exec's point of no return (place 2).
9. **Table and cache.** The 4 MiB table is allocated with `malloc` at every boot, used or not, and its size is a constant. Files that share one of the cache's 1,024 slots push each other out, and a file that passes only by a read-only mount, or anywhere below securelevel 2, is hashed at every check: slower, not weaker.
10. **The vnode lock.** Each 64 KiB piece is hashed with the kernel lock released (decision CK), but the vnode stays locked across the whole file, up to 1 GiB, so others that need that file wait.
11. **A refused batch** leaves its first part in the table.

## Where code and plans disagree
- Plan 21 exempts "workspace files inside a cell", and decision BS makes package entries valid only inside a cell, which implies a check there. The prototype checks nothing at all inside a cell.
- Decision BS takes lists in "only at early boot", stage A6 of the alpha plan loads the list "once in early boot", and the comment in `rc.securelevel` says that in the design the boot loader hands the kernel a list the firmware has measured. The alpha loads it from `/etc/rc`, right after the local file systems are mounted and before the network and any daemon, but after `init` and the start of `/etc/rc`.
- Stage A6 and plan 21 speak of files "on a system path". The prototype has no path rule: in the host, a file that passes runs from any path and nothing else runs anywhere. That is option 1 of finding 13 for the host; for a cell, that option still checks the list, and the prototype checks nothing.
- Plan 21 keeps "immutable flags, securelevel and the scheduled manifest check" as "a second layer". The prototype makes the flag, or a read-only mount, part of the check.
- [Plan 02](../plans/02-kernel-core.md) sets securelevel 2 after boot, and decision AB rests on it. The alpha runs at 2, and its gate `check-sysctl.sh` expects 2.
- Plan 21 admits a file through the release list or the machine-signed record. Only the release list exists.

## Open questions
**1. Separating the list from other signed objects.** The release manifest has the same line format and key, and the first two lines of `SHA256.sig` are a valid detached signature over `SHA256`, so it verifies as a list. (1) **The list carries a signed purpose and release number, or is covered by the release manifest's hash (recommended; signed-manifest.md, question 3).** For: no substitution, no rollback. Against: a header the parser must learn. (2) **A key of its own.** For: no change of format. Against: one more key to hold, and still no rollback protection. The alpha has neither.

**2. How the list reaches the kernel.** (1) **The boot loader loads it with its signature, verifies it with a key built into the verified loader, measures it into the TPM and hands it to the kernel before `init` (recommended).** For: nothing unchecked runs first; the measurement shows what was loaded. Against: needs boot-loader verification and the TPM driver, neither of which exists. (2) **The kernel verifies an Ed25519 signature itself before starting `init`.** For: no boot-loader change. Against: signature code and file reading in the kernel. (3) **`init` loads it before `/etc/rc`.** For: small change. Against: `init` and the shell still ran unchecked, and the key is still read from disk. The alpha does none of these; it loads the list from `/etc/rc` (limit 3).

**3. What a failure does.** (1) **Stop the boot and offer recovery (recommended; the alpha since decision CM, which stops in the single-user shell).** For: fail closed, as decision R asks of policy. Against: a broken list makes the machine unbootable until recovery (finding 4). (2) **Enforce with a small built-in list for recovery only.** For: the machine stays reachable. Against: a second list to keep right. (3) **Go on unchecked, loudly (the alpha before decision CM).** For: always boots. Against: the check can be switched off by breaking the list.

**4. Hash at open or at page-in.** Option 1 is taken by default in the alpha, in part, and is still open for the maintainer. (1) **Execute only from local file systems the kernel controls, with immutable flags and securelevel 2, and refuse a write to a file that has passed while it is mapped or cached (recommended).** For: closes the gap with parts that exist. Against: no execution from FUSE or NFS in the host context. (2) **Per-page hashes checked at page-in.** For: no gap. Against: a hash tree per file and file-system work. (3) **Accept the gap.** The alpha takes from option 1 that a file passes only if it has the system immutable flag or is on a read-only mount, and nobody has it open for writing; `install.site` flags every listed file. It takes securelevel 2 (the image runs at 2), but leaves out the limit to local file systems (a read-only mount of any file system passes), and refusing a write while a file is mapped (limit 1).

**5. What an entry says.** (1) **Hash plus class: host or cell-only (BS), executable, library, script readable by an interpreter (BR), host data (finding 12); no path (recommended).** For: one list serves BR, BS and finding 12. Against: a richer format. (2) **Path, hash and class, as NetBSD's veriexec.** For: a known design. Against: copies and hard links need entries of their own. (3) **Hash only (the alpha).**

**6. Table size.** (1) **Fixed at build time, sized from the release and package lists (recommended).** For: no allocation after boot. Against: a rebuild to grow it. (2) **Sized at load from the list's count.** For: fits any list. Against: a list can ask for much memory. The prototype's size is fixed at build time, but at a round 65,536, not taken from the lists.

**7. Whether host code may come from outside the release.** In the prototype the host runs only release files that cannot change. Plan 21 would admit machine-local files through the machine-signed record (BW); BS keeps package entries for cells; BX sends an operator's own scripts to a cell or to an approved operation. Such a file must now also be flagged, and only securelevel 0 clears the flag. (1) **The release list and the machine-signed record only, both taken in at early boot, where the stage that adds a machine-local entry, approved ones included (BX; plan 21's open choice, option 1), also flags the file; everything else runs in a cell (recommended).** For: what may run in the host cannot grow on a running system (BS). Against: every change to host code waits for a reboot (finding 5); until the record exists nothing made on the machine runs in the host, which is why the alpha does not relink. (2) **The release list only.** For: nothing signed on the machine runs in the host. Against: no signed relinking (U, BA, BW); an operator's host scripts can only go to a cell. (3) **An approved operation (BN) adds an entry and flags the file on a running system.** For: no reboot. Against: reopens the closed table, against BS; needs a key usable at run time (plan 21's open choice, option 2); replacing a flagged file still needs securelevel 0.

## References
Decisions K (revised), U, BA, BN, BR, BS, BW, BX, S, R, H, AB, AO ([decision list](../plans/README.md)), and step 5 of the order of work; [plan 21](../plans/21-logging-audit-integrity.md); [plan 14](../plans/14-boot-chain.md); [plan 02](../plans/02-kernel-core.md); [second audit](../plans/second-audit.md), findings 4, 5, 9, 10, 12, 13; [alpha plan](../plans/alpha-pass.md), stage A6 and the departures table. Code: `scripts/alpha/make-release.py`, `scripts/alpha/site/etc/pukara/rc.vexec`, `scripts/alpha/site/etc/pukara/boot.files`, `scripts/alpha/site/etc/rc.securelevel`, `scripts/alpha/site/etc/rc.conf.local`, `scripts/alpha/site/install.site`, `scripts/alpha/site/usr/pukara/libexec/check-immutable.sh` and `check-sysctl.sh`, `prototype/kernel-tools/pukara-kctl.c`, `prototype/kernel-tools/vexec-test.sh`, `prototype/kernel-tools/vexec-cache-test.sh`, `scripts/alpha/boot-test.py`, `patches/prototype/0101-cells-and-load-time-verification.patch` (`sys/kern/kern_pukara.c`, `sys/sys/pukara.h`, hooks in `kern_exec.c`, `exec_elf.c`, `uvm_mmap.c`); OpenBSD 8.0 `etc/rc`, `sys/kern/exec_script.c`, `sys/kern/spec_vnops.c`.
