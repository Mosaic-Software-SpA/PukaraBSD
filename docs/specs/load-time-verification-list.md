# Load-time verification list

Draft written during the alpha pass on 2026-12-02, beside prototype code; not yet reviewed under decision Z. It describes what the prototype does and what the design still needs.

## Purpose
Decision AO names "the load-time verification list" as one of six interfaces to specify. Decision K (revised) puts a kernel check in tier 1: a file is executed or loaded as code only if its hash is in the release-signed list, or in the machine-signed record for files made on the machine (plan 21). This draft says how the alpha makes the list, how it reaches the kernel, what the kernel checks and when, what it deliberately does not check, and the known limits.

## Scope
In scope: `/etc/pukara/vexec.manifest` and its signature, as `scripts/alpha/make-release.py` makes them; `scripts/alpha/site/etc/rc.securelevel`, which loads them at boot; `vexec-add` in `prototype/kernel-tools/pukara-kctl.c`; and the kernel side in `patches/prototype/0101-cells-and-load-time-verification.patch` as committed at `HEAD`. Another agent is changing the working copy of that patch so that it compiles, and `rc.securelevel` may change too; this draft describes the committed patch and `rc.securelevel` as read on 2026-12-02.

Out of scope: the release manifest ([signed-manifest.md](signed-manifest.md)); the cell rules ([cell-interface.md](cell-interface.md)), which share the sysctl node; the machine-signed record (decisions U, BA, BW), which does not exist yet; package lists (decision BS), which do not exist yet.

## Terms
- **List.** The text file `/etc/pukara/vexec.manifest`.
- **Entry.** One line of the list: a path and a SHA-256 hash. The kernel keeps only the hash.
- **Table.** The kernel's set of hashes.
- **Mode.** `off`, `report` or `enforce` (0, 1, 2).
- **Host context.** Processes with cell number 0. **In a cell:** any other number.
- **Check.** `vexec_check()` in `sys/kern/kern_pukara.c`.

## How the list is made
`make-release.py` was being changed while this was written. This section follows its working copy as read on 2026-12-02. The committed version (`HEAD`) differed: it skipped hard links, chose libraries by `.so` in the name, and could mangle a path that starts with a dot.

`make-release.py` reads the two OpenBSD sets, the `etc.tgz` archive inside `base80.tgz` (`/var/sysmerge/etc.tgz`, which the installer unpacks on a new install), and the site set:
1. A file is listed if it has any execute bit, or if its first bytes are an ELF header of type `ET_EXEC` or `ET_DYN` (a program or a shared object), whatever its name and mode. Object files and archives are not listed.
2. Hard links are listed under their own names with the hash of the file they link to, so `/bin/sh` and `/bin/ksh` both appear. Symbolic links and directories are not listed; any other member type stops the script.
3. A site file at the same path as an OpenBSD file replaces it: only the site file's hash is listed for that path.
4. The path is `/` followed by the member name without its leading `./`. The script stops at a path that is not absolute, has an empty, `.` or `..` component, holds a control character (below 0x20, or 0x7F), or is not valid UTF-8.
5. The hash is SHA-256 of the file's bytes.
6. Boot code under `/usr/mdec/` has execute bits and is listed, although the system never runs it.
7. The script stops if more than 65,536 files would be listed.

### Format
1. UTF-8 (ASCII for every path in OpenBSD's sets), LF line endings, no header, no comments, no blank lines; the last line ends with LF.
2. Each line is `SHA256 (` PATH `) = ` HEX LF, with PATH as above and HEX 64 lowercase hexadecimal digits. This is the same line format as the release manifest.
3. Lines are sorted by PATH in code-point order. Each PATH appears once; the same HEX may appear on several lines.
4. PATH may contain `)` or ` = `. Nothing that reads the list today uses PATH, so this is harmless now, but a reader that splits on the first `)` would misread such a line.

### Signature
`signify -S -s pukara-test-release.sec -m vexec.manifest -x vexec.manifest.sig`: a detached signature. The file is `untrusted comment: verify with pukara-test-release.pub` LF, then Base64 of 74 bytes (`Ed`, the 8-byte key number, the 64-byte Ed25519 signature) LF. The signature covers the list's bytes only. The key is the same test key that signs the release manifest. The list and its signature are installed from `site80.tgz`, so at install time they are covered by the release manifest as well.

## How the list reaches the kernel
`/etc/rc` runs `sh /etc/rc.securelevel` just before it raises the securelevel to 1. By then it has applied `sysctl.conf`, run `netstart`, loaded `pf.conf` and started `syslogd`, `ntpd` and other daemons; after it, `sshd`, `smtpd`, `cron` and `rc.local` start. `rc.securelevel` then:
1. If `/usr/pukara/bin/pukara-kctl` is not executable, says so and stops. If `pukara-kctl vexec-status` fails, prints that the kernel has no load-time verification (`bsd.base` or a stock kernel), and stops.
2. If `/etc/pukara/vexec.mode` does not hold `report` or `enforce`, prints that verification is off, and stops.
3. Runs `signify -V -q -p /etc/signify/pukara-test-release.pub -x vexec.manifest.sig -m vexec.manifest`. On failure it prints "THE VERIFICATION LIST DOES NOT VERIFY; NOTHING IS ENFORCED" and stops.
4. Runs `pukara-kctl vexec-add /etc/pukara/vexec.manifest` and, if that succeeds, `pukara-kctl vexec-mode MODE`.

### `pukara-kctl vexec-add`
1. Reads the file line by line. A trailing LF is removed; an empty line is skipped.
2. Every other line must start with `SHA256 (`, have `) = ` before its last `=`, and end in exactly 64 characters after `= `, each in `0-9a-f`. Anything else stops the program with an error and loads nothing. Upper-case hex and a CR are errors. A last line without LF is accepted. The path is not read.
3. More than 65,536 lines, or none, is an error.
4. The hashes go to the kernel in batches of 1,024 (32 KiB) per `sysctl` call. If the kernel refuses a batch, the program stops; earlier batches stay loaded.
5. It opens and reads the file again after `signify` has read it, so the bytes loaded are not necessarily the bytes verified. Only root can change the file in between.

## The kernel interface
`sysctl` node `kern.pukara` (`CTL_KERN`, 92). Writes need user ID 0 in the host context.

| Name | Number | Type | Behaviour |
|---|---|---|---|
| `KERN_PUKARA_VEXEC_ADD` | 5 | write only | n × 32 bytes, each a SHA-256; 32 to 65,536 bytes, a multiple of 32 |
| `KERN_PUKARA_VEXEC_MODE` | 6 | int | read: the mode; write: a higher mode only |
| `KERN_PUKARA_VEXEC_COUNT` | 7 | int, read only | hashes in the table |
| `KERN_PUKARA_VEXEC_DENIED` | 8 | int, read only | files refused, or that would have been in `report` |

The table is allocated once in `pukara_init()` at boot: 131,072 slots of 32 bytes (4 MiB), open addressing with linear probing, the slot chosen by the first four bytes of the hash, all zeros meaning empty. It holds at most 65,536 distinct hashes (`PUKARA_VEXEC_MAXHASHES`). A cache of 1,024 entries is allocated beside it.

## What is checked, and when
The check runs at four places, only for a process in the host context that is not a kernel process, and only while the mode is `report` or `enforce`:
1. `check_exec()`: every `execve`. For a `#!` script this covers the script file and then, through the second `check_exec()` call that `exec_script` makes, its interpreter.
2. `elf_load_file()`: the ELF interpreter (`ld.so`) of a dynamic program.
3. `sys_mmap()`: a regular file mapped with `PROT_EXEC`, which is how `ld.so` loads every shared library.
4. `sys_mmap()` again: in `enforce` mode, a regular file mapped without `PROT_EXEC` gets a maximum protection without `PROT_EXEC`, so `mprotect` cannot make it code later.

The check: if the file is not a regular file, return `EPERM` in `enforce` and allow in `report`, with no log line and no count. Otherwise read its attributes; if the cache holds an entry for it whose file system, file number, size, generation, modification time and change time (to the nanosecond) all match, allow. If the file is larger than 1 GiB (`PUKARA_VEXEC_MAXFILE`), refuse. Otherwise hash the whole file in 64 KiB reads, at the time of the call; if the hash is in the table, store the cache entry (slot: file number modulo 1,024) and allow; if not, refuse. "Refuse" means `EPERM` in `enforce` and allow in `report`; either way the denied counter rises and a line goes to the kernel log, `vexec: refused|would refuse WHAT of NAME by COMMAND[PID] uid UID: sha256 HEX is not listed`, or "cannot be read for hashing, error N".

## Rules
Each is a testable statement about the committed prototype.
1. The mode starts at `off` at every boot.
2. A write to the mode that is not higher than the current mode, or is above 2, fails with `EINVAL` and changes nothing.
3. Raising the mode with an empty table fails with `ENOENT`.
4. Once the mode is not `off`, every write to `VEXEC_ADD` fails with `EPERM`; the table never changes again before reboot.
5. A hash of 32 zero bytes is refused with `EINVAL`; a hash already present is accepted and not counted twice.
6. The 65,537th distinct hash fails with `ENOSPC`; hashes earlier in the same write stay in the table.
7. In `enforce`, a host process cannot execute, use as ELF interpreter, or map with `PROT_EXEC` a regular file whose SHA-256 is not in the table; the call fails with `EPERM`.
8. In `enforce`, the same applies to an executed object that is not a regular file.
9. Listed content runs from any path, including `/tmp` (`vexec-test.sh`).
10. A file refused once is refused again; a refusal is never cached.
11. A listed file changed through the file system after it passed is hashed again and refused.
12. In `report`, nothing is refused, and each file that would have been is logged and counted.
13. In a cell, nothing is checked.

## Errors and what happens
| Error | What happens |
|---|---|
| list signature fails | message on the console; mode stays `off`; the table stays open |
| a line of the list is malformed, or more than 65,536 lines | `pukara-kctl` stops; nothing loaded; mode stays `off`; the table stays open |
| the kernel refuses a batch | earlier batches stay; mode stays `off`; the table stays open |
| `vexec.mode` is missing or says `off` | nothing loaded |
| the kernel has no `kern.pukara` (`bsd.base`) | message; nothing else |
| a file cannot be read, is too large or shrinks while hashed | refused in `enforce`, logged in both modes |

In every failure the boot goes on, and any root process can later fill the open table with any hashes and raise the mode. The comment in `rc.securelevel` says so: the prototype only reports.

## What is deliberately not checked
- Code inside a cell: the cell is its boundary (plan 21; decision S).
- Kernel processes (`PS_SYSTEM`).
- What an interpreter reads: `sh file`, sourced files, `perl file`, commands on a command line or standard input. Decision BR builds this in stages; stage 1's query "would this file be allowed to execute" and its check of listed files when they are opened are not in the prototype.
- Memory that was never a file: anonymous memory made executable within OpenBSD's W^X rules.
- The kernels, `bsd.rd`, the boot loader, and firmware loaded by the kernel or the boot loader (finding 12).
- Data and configuration files that yield commands or authority (finding 10).

## Known limits
1. **The hash is taken at open, not at page-in.** Pages are read later from the file. Content changed after the check without passing through the file system the kernel sees (the raw disk, a remote or FUSE file system, decision H) is not seen. The patch says the check needs immutable flags and securelevel 2 beside it; the alpha sets neither.
2. **The cache trusts file attributes.** Whoever can write the raw disk, or answers for a remote or FUSE file system, can keep size and times while changing content.
3. **The list arrives late.** Everything started before `rc.securelevel` ran unchecked and keeps running, with the mappings it already has. Root at that stage, for example through a changed `rc.conf.local` value or a `!` line in a `hostname.if` file (plan 21), can load its own list and raise the mode first; the real list is then refused with `EPERM` and `rc.securelevel` only prints the error.
4. **The list, its signature, the key and the mode file are read from the disk they protect.** Root can replace all four for the next boot. `vexec.mode` is not signed.
5. **Interpreters.** A listed shell runs any file it is given (`vexec-test.sh` shows it). The process flag of decisions BR and BX, which would make a shell refuse an unlisted file, does not exist.
6. **Relinked files.** A file relinked on the machine has a hash no release list holds. The alpha turns relinking off (`library_aslr=NO`, a kernel relink kit that does nothing, and `install.site` removing the other kits), which is a departure from decision U. The machine-signed record (BA, BW) does not exist.
7. **Updates.** A changed base file is refused until a new list is loaded at the next boot (finding 5).

## Where code and plans disagree
- Plan 21 exempts "workspace files inside a cell"; decision BS makes package entries valid only inside a cell, which implies a check inside cells. The prototype checks nothing at all inside a cell.
- Decision BS takes lists in "only at early boot", the alpha plan's stage A6 says the list is "loaded once in early boot", and the comment in `rc.securelevel` says the boot loader should hand over a measured list. The alpha loads it from `/etc/rc`, after the network and many daemons have started.
- Stage A6 and plan 21 speak of files "on a system path". The prototype has no path rule: the host runs listed content from any path and nothing else from any path. That matches option 1 of finding 13.
- Decision BR's stage 1 includes a check of listed files when they are opened and a query "would this file be allowed to execute". The prototype has neither.
- Plan 21 lets the release list or the machine-signed record admit a file. Only the release list exists.

## Open questions
**1. Separating the list from other signed objects.** The release manifest has the same line format and the same key, and the first two lines of `SHA256.sig` are a valid detached signature over `SHA256`, so it verifies as a list. (1) **The list carries a signed purpose and release number, or is covered by the release manifest's hash (recommended; signed-manifest.md, question 3).** For: no substitution, no rollback. Against: a header the parser must learn. (2) **A key of its own.** For: no change of format. Against: one more key to hold, and still no rollback protection.

**2. How the list reaches the kernel.** (1) **The boot loader loads it with its signature, verifies it with a key built into the verified loader, measures it into the TPM and hands it to the kernel before `init` (recommended).** For: nothing unchecked runs first; the measurement shows what was loaded. Against: needs boot-loader verification and the TPM driver, neither of which exists. (2) **The kernel verifies an Ed25519 signature itself before starting `init`.** For: no boot-loader change. Against: signature code and file reading in the kernel. (3) **`init` loads it before `/etc/rc`.** For: small change. Against: `init` and the shell still ran unchecked, and the key is still read from disk.

**3. What a failure does.** (1) **Stop the boot and offer recovery (recommended).** For: fail closed, as decision R asks of policy. Against: a broken list makes the machine unbootable until recovery (finding 4). (2) **Enforce with a small built-in list for recovery only.** For: the machine stays reachable. Against: a second list to keep right. (3) **Go on unchecked, loudly (today).** For: always boots. Against: the check can be switched off by breaking the list.

**4. Hash at open or at page-in.** (1) **Execute only from local file systems the kernel controls, with immutable flags and securelevel 2, and refuse a write to a file that has passed while it is mapped or cached (recommended).** For: closes the gap with parts that exist. Against: no execution from FUSE or NFS in the host context. (2) **Per-page hashes checked at page-in.** For: no gap. Against: a hash tree per file and file-system work. (3) **Accept the gap.**

**5. What an entry says.** (1) **Hash plus class: host or cell-only (BS), executable, library, script readable by an interpreter (BR), host data (finding 12); no path (recommended).** For: one list serves BR, BS and finding 12. Against: a richer format. (2) **Path, hash and class, as NetBSD's veriexec.** For: a known design. Against: copies and hard links need entries of their own. (3) **Hash only (today).**

**6. Table size.** (1) **Fixed at build time, sized from the release and package lists (recommended).** For: no allocation after boot. Against: a rebuild to grow it. (2) **Sized at load from the list's count.** For: fits any list. Against: a list can ask for much memory.

## References
Decisions K (revised), U, BA, BR, BS, BW, BX, S, R, H, AO ([decision list](../plans/README.md)), and step 5 of the order of work; [plan 21](../plans/21-logging-audit-integrity.md); [plan 14](../plans/14-boot-chain.md); [second audit](../plans/second-audit.md), findings 4, 5, 9, 10, 12, 13; [alpha plan](../plans/alpha-pass.md), stage A6. Code: `scripts/alpha/make-release.py`, `scripts/alpha/site/etc/rc.securelevel`, `scripts/alpha/site/etc/rc.conf.local`, `scripts/alpha/site/install.site`, `prototype/kernel-tools/pukara-kctl.c`, `prototype/kernel-tools/vexec-test.sh`, `patches/prototype/0101-cells-and-load-time-verification.patch` (`sys/kern/kern_pukara.c`, `sys/sys/pukara.h`, hooks in `kern_exec.c`, `exec_elf.c`, `uvm_mmap.c`); OpenBSD 8.0 `etc/rc`, `sys/kern/exec_script.c`.
