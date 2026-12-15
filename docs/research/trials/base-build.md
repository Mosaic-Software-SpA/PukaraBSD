# Trial: building OpenBSD 8.0's base for decisions FF and FI

TRIAL ONLY. Nothing here is part of the release; the alpha still installs
OpenBSD's own binary sets. Patches: `patches/base-trial/` (0001 and 0004:
FF, 0002 and 0003: FI, `job.sh`: the builder job of parts 2 and 3,
`whole-base-job.sh`: the job of "The whole base", at the end). Numbers
marked *estimate* come from no test.

## Part 1, by reading (OpenBSD 8.0 src.tar.gz, sys.tar.gz, base80.tgz)

There is no comp80.tgz in this project's download; the comp set was read
from its set lists only (`distrib/sets/lists/comp/{mi,md.amd64}`).

### Where the three are built (all three are built on amd64)

| Directory | Condition | What it installs |
|---|---|---|
| `gnu/lib/libiberty` | none (`gnu/lib/Makefile`, `SUBDIR+=` unconditional) | `libiberty.so.13.0` (base), `libiberty.a`, `libiberty_p.a` (comp), `libiberty.info` (man); runs `makeinfo` at build time |
| `gnu/lib/libreadline` (+ `doc/`) | none | `libreadline.so.6.0` (base), `.a`, `_p.a`, `/usr/include/readline/*.h` (comp; headers through `include/Makefile`'s `RDIRS`), `readline.info`, `history.info` (man) |
| `gnu/usr.bin/texinfo` | none (`gnu/usr.bin/Makefile`) | `info infokey install-info makeinfo texi2dvi texi2pdf texindex`, `/usr/share/texinfo/*` (base), `info.info info-stnd.info texinfo` and the `dir` file (man) |

### What uses them

| User | How | Built on amd64 | Its files |
|---|---|---|---|
| `gnu/usr.bin/binutils` (opcodes, bfd, gdb) | gdb links `-lreadline -liberty` (`gdb/Makefile.in`: `READLINE = -lreadline`, `LIBIBERTY = -liberty`); `makeinfo` for its manuals | yes (not on aarch64, powerpc64, riscv64) | `/usr/bin/gdb`, `gdb.info gdbint.info annotate.info stabs.info` (comp) |
| `gnu/usr.bin/binutils-2.17` (opcodes, bfd, binutils, ld, gas) | `binutils/` and `ld/` link `-liberty`, `gas` too; `makeinfo` | yes | base: `/usr/bin/objcopy`, `/usr/bin/strings` (both NEEDED `libiberty.so.13.0`, readelf -d); comp: `addr2line c++filt gprof objdump readelf as ld.bfd`, `/usr/libdata/ldscripts`, `as.info ld.info bfd.info binutils.info` |
| `gnu/usr.bin/cvs` | `makeinfo` for `cvs.info`, `cvsclient.info`; `install-info` at install | yes | the info files only (cvs itself does not link the three) |
| `usr.sbin/amd/doc` | `makeinfo`, `install-info` | yes | `amdref.info` (man) |
| `include/Makefile` | `RDIRS` names `../gnu/lib/libreadline` (headers) | yes | `/usr/include/readline` |
| `gnu/usr.bin/cc`, `gnu/lib/libstdc++-v3` | libiberty | no (gcc4 architectures only) | – |

Not users: `bc`, `sftp`, `ftp`, `ksh`, `bgplgsh` use libedit (bgplgsh
includes `<readline/readline.h>` but from `lib/libedit`, `-ledit`;
readelf -d of base80's binary: libedit). LLVM, clang, lld, lldb do not
name libiberty or libreadline (lldb uses libedit).

In base80.tgz (readelf -d over every executable and shared object): no
file needs `libreadline.so`; two need `libiberty.so`: `usr/bin/objcopy`,
`usr/bin/strings`. Of /usr/bin/strip, ar, ld, nm, size none: strip is
llvm-objcopy, ar is llvm-ar, ld is lld, nm and size are OpenBSD's own.

### So what leaves base with them (FF)

- The legacy toolchain, precisely: `gnu/usr.bin/binutils` (gdb, with its
  bfd and opcodes) and `gnu/usr.bin/binutils-2.17` (GNU objcopy, strings,
  objdump, readelf, addr2line, c++filt, gprof, as, ld.bfd, ldscripts).
- From base80 itself: `objcopy`, `strings`, `libiberty.so.13.0`,
  `libreadline.so.6.0`, the texinfo programs and `/usr/share/texinfo`;
  from comp and man, the files above.

### What else breaks

- **The boot blocks and the release.** `sys/arch/amd64/stand/{boot,cdboot,
  cdbr,mbr,pxeboot}` and `efiboot` (`OBJCOPY?= objcopy`) and
  `distrib/amd64/{ramdisk_cd,ramdiskA,iso}` run `objcopy`. Without
  binutils-2.17 they need another objcopy: `llvm-objcopy` is built (in
  `gnu/usr.bin/clang`) but installed only as `strip`. Not changed by the
  trial.
- `strings(1)` leaves base with nothing in its place.
- Debugging: gdb goes; lldb stays (built on amd64).
- The set lists `distrib/sets/lists/{base,comp,man}` name the removed
  files (`checkflist` would complain); `/usr/share/info` stays as an empty
  directory from mtree. Not changed by the trial.
- cvs keeps working, without its info manuals.

## Part 2, measured

Builder guest: OpenBSD 8.0 GENERIC.MP under QEMU TCG (no hardware
virtualization), 6 processors, 4 GB, OpenBSD clang 22.1.6; host shared
with other work. One run, OpenBSD's own flags (`times.txt` of the
measuring run):

| Piece | Seconds | Compile lines | C/C++ source lines |
|---|---|---|---|
| `make obj` over the whole tree | 543 | – | – |
| `lib/libc`, `make -j6` | 1018 | 2331 (each file static, PIC and profiled) | 125,270 |
| `bin` then `sbin`, `make -j6` | 476 | 484 | 358,727 |
| LLVM `libLLVMSupport` (C++), `make -j6` | 770 | 178 | 79,053 |

Source lines counted on the host (`.c .cc .cpp`, tests excluded; this
counts files that amd64 does not build too): lib 578k, bin 71k, sbin 288k,
usr.bin 728k, usr.sbin 785k, libexec 46k, games 98k, gnu/usr.bin/perl
252k, cvs 92k, gnu/usr.sbin 24k; the compiler: llvm 2,750k, clang 1,248k,
lldb 552k, lld 91k (about 3,950 `.cpp` names in `gnu/usr.bin/clang/*/Makefile`).

**Estimates** (no test made these; from the rates above):
- Base without the compiler: libraries about 578k lines at libc's rate
  (8.1 s per 1000 lines, three builds per file) about 4,700 s; programs
  about 2,380k lines at bin+sbin's rate (1.33 s per 1000) about 3,200 s;
  libc++ and the rest of gnu/lib, share, includes, installs, make obj
  about 2,000 s. **About 2.8 hours**, *estimate*. The job's own crude stop
  rule (24 times libc's time) said 24,432 s, 6.8 hours, and stopped the
  measuring run; that rule treats all code as library code built three
  times, so it is an upper bound. My decision: build anyway (third run,
  `MEASURE=no`).
- The compiler alone: 3,950 C++ files at LLVMSupport's 4.3 s per file is
  4.7 hours; the built LLVM/clang/lld/lldb lines at its 9.7 s per 1000
  lines (about 3.5M of the 4.6M are built, *guess*) is 9.5 hours. **About
  5 to 9.5 hours**, *estimate*; a whole `make build` **about 8 to 12
  hours** here.

## Part 3, the trial build (third run: 7,084 s in the guest, status 1)

How (`patches/base-trial/job.sh`): pristine src and sys (hashes checked
against SHA256.lock), `make obj` as release(8) says, patches 0001 and
0002, the patched `share/mk` installed into the guest's /usr/share/mk
(the first step of `make build`; the guest is a throwaway layer). The
guest's libreadline (.so, .a), libiberty.a, /usr/include/readline and the
texinfo programs were moved away, so nothing could use them by accident;
libiberty.so stayed because the guest's own objcopy needs it. The
compiler ran as `cc --sysroot=DESTDIR` (as OpenBSD's Makefile.cross
does); DESTDIR started with a copy of the guest's /usr/lib, which the
install of lib/ replaced. Then per top directory `make -j6` and `make
install DESTDIR=...`: includes, lib, gnu/lib, bin, libexec, sbin,
usr.bin, usr.sbin, share, games, gnu/usr.bin/cvs, gnu/usr.bin/perl,
gnu/usr.sbin, sys. Not built: gnu/usr.bin/clang (the compiler, lld,
lldb), etc/ (`make distribution`), the release.

Stage times (`times.txt`, seconds): includes 111, lib 3104 ok, gnu/lib
608 ok, bin 106 ok, libexec 27 FAILED, sbin 346 ok, usr.bin 33 FAILED,
usr.sbin 1620 ok, share 69 ok, games 156 ok, cvs 0 FAILED, perl 0
FAILED, gnu/usr.sbin 12 ok, sys 248 FAILED.

Where it stopped and why:
- **libexec, ld.so** (`stage-libexec.log`, line 77): `ld: error:
  undefined symbol: memset`. With the option the compiler zeroes large
  local arrays by a call to memset, and ld.so is linked without libc.
  A consequence of FI: ld.so needs either its own memset or the option
  off (`AUTOVARINIT=` in its Makefile). Not decided here.
- **usr.bin, bgplg/bgplgsh** (`stage-usr.bin.log`, line 68): `fatal error:
  'readline/readline.h' file not found`. bgplgsh links libedit, but at
  build time it takes the headers in /usr/include/readline, which came
  from gnu/lib/libreadline. A consequence of FF found by the build, not
  by the reading: a fix is needed for bgplgsh before libreadline can go
  (for example installing libedit's readline.h there; lib/libedit has a
  readline/ directory whose SUBDIR line is commented out). usr.bin
  stopped there (make without -k), so ssh, sftp, bc, ftp and the other
  programs after it were not built.
- **cvs and perl**: `make: no target to make.` The job's fault: these use
  Makefile.bsd-wrapper, which the job did not name. Not built.
- **sys** (`stage-sys.log`, line 1143): `sh: DESTDIR/dev/MAKEDEV: No such
  file or directory` while installing stand/vmboot. The job's fault: the
  DESTDIR had no `make distribution`. The boot blocks compiled before it
  (with the guest's objcopy, which needs libiberty.so).

FI evidence (`autoinit-count.txt`): compile lines 9,941; with
`-ftrivial-auto-var-init=zero` 9,199; without 742. All 742 are under
sys/ (the boot blocks, which set their own CFLAGS, and the kernels that
`sys/arch/amd64/compile` builds with OpenBSD's unpatched kernel makefile,
without patch 0004). C++ compile lines (libc++, libc++abi): 227, all 227
with the option, so the compiler accepts it for C++. The probe
(`probe.txt`) is NOT valid: the job asked make for CFLAGS with `make -V
CFLAGS`, which gave the unexpanded text, so the probe's compiles failed
(`job.log`: "no such file or directory: '${PIPE}'"); its "unclear" lines
show nothing. A zeroed variable in a built program is therefore not
shown by this trial; only the compile lines are.

FF evidence: `three-in-logs.txt` lists no `-lreadline`, `-liberty`,
`makeinfo` or `install-info` in the build logs of the stages that ran
(0 lines). `needed-three.txt`: 0 files in the
DESTDIR need libreadline or libiberty (readelf -d). The control of that
check is broken: bc was not built (usr.bin stopped), so "libedit among
bc's libraries: 0" shows nothing. Of the asked programs only bin/sh,
bin/ksh, bin/ls (and sbin/fdisk) were built; ssh, sftp, bc, ftp were not.

DESTDIR against base80.tgz (`dest-files.txt`; 7,406 paths in base80,
10,566 in DESTDIR): in base80 only, 2,923 paths, mostly what was not
built (usr/libdata 2,249: perl; usr/bin 318, usr/libexec 61, usr/sbin
sshd and makewhatis: the stopped stages; etc/ 170 and var/: no `make
distribution`); and the expected ones: libiberty.so.13.0,
libreadline.so.6.0, usr/share/texinfo (4). In DESTDIR only: 6,083,
mostly usr/include (5,708) and the static libraries (usr/lib 233) of the
comp set, usr/games (game set), var/db/libc.tags, /sys (kernel sources
link). /usr/include/readline is in DESTDIR as an empty directory, from
mtree. No other difference was looked at; the comparison is not a test
of FF, because half of base was not built.

## What it would take to boot-test it

Finish the build (fix the two findings above, run the wrappers with
-f Makefile.bsd-wrapper, `make distribution` into the DESTDIR), make the
sets from the DESTDIR (`etc/make release` with a noperm filesystem, as
release(8) says), give make-release.py those sets in place of base80.tgz,
and run the gate. Also: an objcopy for the boot blocks and the ramdisk
makefiles without binutils-2.17 (llvm-objcopy is built, as strip), and
the set lists. Not attempted.

## After the trial: ld.so (decision GT, 2026-12-12)

The maintainer chose that `ld.so` gets its own `memset` (decision GT).
`patches/base-trial/0003-fi-ld.so-own-memset.patch` adds it to `util.c`,
hidden and not in `Symbols.map`; `patches/base-trial/ldso-job.sh` builds
`libexec/ld.so` three times in the builder (276 s in all):

| Build | Result |
|---|---|
| As OpenBSD has it (the control) | links; no compile line has the option |
| Patch 2 only (the option) | 23 compile lines with the option; `ld: error: undefined symbol: memset`, referenced by `loader.c:1122` and `library.c:101` |
| Patches 2 and 3 | links; `memset` is `FUNC LOCAL HIDDEN`; no undefined symbol; the makefile's test program, which has the new `ld.so` as its dynamic linker, prints `ok!` |

`library.o`, `loader.o` and `resolve.o` are the objects that call `memset`;
`boot.o`, which runs before `ld.so` has relocated itself, does not.

On the stage 1 image, in single-user mode on a throwaway layer, the new
file took `/usr/libexec/ld.so`'s place: 19 dynamic programs of base
(awk, perl with three modules, ssh, openssl, ldd, tmux, sed, sort, dig,
sshd, vi, ftp, bc, file, signify, nc, tcpdump, gzip, doas) gave the same
first lines of output as with OpenBSD's `ld.so` just before (three of
them print nothing with the arguments used, under either).

Not done: a boot to multi-user mode with it (the file is on the
verification list by its hash); the archive `ld.so.a` that OpenBSD relinks
`ld.so` from; a release that carries it; any measurement.

## The whole base, as release(8) builds it (2026-12-13 to 2026-12-15)

`patches/base-trial/whole-base-job.sh`, in the builder guest (OpenBSD 8.0,
under QEMU without hardware virtualisation; 6 to 8 emulated processors,
8 GB), on a kept layer with disks of its own for the source, the objects
and the destination. The source is OpenBSD 8.0's with its errata, the four
trial patches (0001 to 0004) and the kernel patches `patches/0001` to
`0007`. What FF takes out was also moved out of the guest (the two
libraries, the readline headers, texinfo, and every program of the legacy
toolchain: `gdb objcopy strings as ld.bfd objdump readelf addr2line
c++filt`), so that nothing could run or link it. That is stricter than FF,
which moves them to an optional set; it is what found the first three
points below.

Stages and their time in the guest: unpack 806 s, obj 783 s, includes
210 s, lib 4,306 s, gnu/lib 996 s, all 80,338 s (22 hours 19 minutes; it
stopped at the boot blocks, with everything before them built, and five
short runs finished it), install 668 s, distribution 737 s, kernels
3,221 s, sets 271 s. The times are an emulator's.

### What the build of the boot code needs from the legacy toolchain

Each stopped the build in `sys/arch/amd64/stand`, one after the other:

| Tool | Who calls it | What happened without it |
|---|---|---|
| GNU `objcopy` | the UEFI loader (`efiboot`: `objcopy --target=efi-app-x86_64`), the BIOS blocks, the release makefiles | With llvm-objcopy in its place (trial patch 5): `mbr` and `cdbr` built; at `BOOTX64.EFI`, `objcopy: error: invalid output format: 'efi-app-x86_64'`. llvm-objcopy cannot write the loader this system boots by. Patch 5 is withdrawn |
| GNU `as` | `biosboot`, `boot`, `pxeboot`, `cdboot`: their `.S` files are assembled with `-no-integrated-as` | `cc: error: unable to execute command`. The guest's `as` needs `libiberty.so.13.0` to start (`can't load library`) |
| GNU `objdump` | `boot`'s check (`check-boot.pl`: `/usr/bin/objdump -h`), the UEFI loader's link rule (`objdump -t`, undefined symbols), the kernel's check of `locore.o` (`objdump -D`) | `Can't exec "/usr/bin/objdump"` at `boot` |

The kernel's makefile passes `-no-integrated-as` too, but only to the
script that makes a header from compiler output (`genassym.sh`). The same
script ran for `mbr` and `cdbr` while there was no `as`, and they built.
The kernels themselves were built after `as` was back, so this run does
not show that they build without it.

To reach the later stages, the guest's own three programs and
`libiberty.so.13.0` were put back (the job records each by its hash), and
patch 5 was taken out of the tree. So what was built after that point,
the boot code and the kernels among it, was built with GNU `objcopy`,
`as` and `objdump` at hand, as on OpenBSD; nothing in the tree links
either library (no `-lreadline` or `-liberty` in any log).

What follows from it: FF as it is worded holds for what is installed, but
a machine that builds a release needs the legacy toolchain and
`libiberty.so` on it. `installboot` reads `/usr/mdec/biosboot` on every
run and writes `/usr/mdec/boot` into an encrypted volume, so the BIOS
blocks cannot simply be left out of base either. OpenBSD builds
`llvm-objdump` and `llvm-readelf` in base; whether they can take
`objdump`'s place in the three checks was not tried (`check-boot.pl`
reads columns that `llvm-objdump -h` does not print, by reading).

### What came out

- The sets: `base80.tgz` (546,065,163 bytes; OpenBSD's is 530 MB),
  `comp80.tgz`, `man80.tgz`, `game80.tgz`, `bsd`, `bsd.mp`, and the boot
  files (`BOOTX64.EFI` 152,576 bytes). 18,224 files in the destination.
- `checkflist`: 118 files that the set lists name are not in the
  destination, and no file in the destination is missing from the lists.
  The 118 are FF's: 16 programs (`addr2line as c++filt gdb info infokey
  install-info ld.bfd makeinfo objcopy objdump readelf strings texi2dvi
  texi2pdf texindex`), the two libraries in their three forms, 6 readline
  headers, 49 linker scripts, 18 info files, 4 files of texinfo and 19
  manual pages. `maketars` says the same of the two shared libraries.
- No executable or shared object in the destination needs `libreadline`
  or `libiberty` (llvm-readelf over each; the control: it finds `libedit`
  in `bc`). The first time this check ran it used the hidden GNU
  `readelf`, found nothing and its control failed; it was run again.
- `bgplgsh` is built, against libedit's own `readline.h` (patch 4, which
  turns on a directory OpenBSD has commented out). `/usr/include/readline`
  then holds `readline.h` and `history.h`.
- `ld.so` has its own `memset`, local and hidden (patch 3, decision GT),
  and is in the set.
- Zero-initialised stack variables (FI, patch 2): of the 12,038 compile
  lines of the long run (lib, gnu/lib, all), 11,876 carry
  `-ftrivial-auto-var-init=zero`, all 5,511 C++ lines among them. The 162
  without it are all perl's: its own makefiles do not take the flag from
  `sys.mk`. In the later stages (the short runs of all, the kernels), 83
  of 11,509 lines are without it, all in the boot blocks
  (`sys/arch/amd64/stand`).
- `strings(1)` is not in the sets and has nothing in its place.

### Faults of the trial's job, each of which stopped a run

- It built the whole tree before it installed anything, where `make
  build` installs each top directory before the next is built. The boot
  blocks then found no `objcopy` at all, 22 hours in.
- Its check that the `as` put back runs tested the status of the wrong
  command, so a run was spent finding that `as` needs `libiberty.so`.
- Root's install ran without the umask of `make build` (007), so the
  build user could not write the script that links `sshd` again; the
  distribution stage stopped there.

### Not done

- No install and no boot of these sets. A release with this `base80.tgz`
  in place of OpenBSD's, its image and the boot test need about 5 GB on
  the build's disk, which had 3 GB free when the sets were made.
- The stages after `checkflist` (`distrib`: the ramdisks and the install
  media from this tree; `sha`).
- perl with the option; the set lists changed to match; the optional set
  that would carry the legacy toolchain; an `xenocara` build.
- The sets are not reproducible builds as far as anyone has checked: they
  were made once.

### Decided on these facts (2026-12-15, by the maintainer)

- HA: the machine that builds a release installs the optional set with
  the legacy toolchain; installed systems do not carry it. That set is not
  built yet.
- HB: perl is built with the option like the rest of userland. Tried the
  same day; see below.
- HC: `strings(1)` leaves base with nothing in its place.
- HD: the BIOS boot blocks stay as OpenBSD has them; `installboot` is not
  changed.

### perl with the option (HB, 2026-12-15)

`patches/base-trial/0006-fi-perl-zero-auto-vars.patch` hands the option to
perl's `Configure` as an addition to `ccflags`, after the hints.
`patches/base-trial/perl-job.sh`, on the layer and disks of the whole-base
job, with 8 emulated processors:

| Step | Result |
|---|---|
| perl's own tests (`test_harness`, 8 at a time) on perl as the whole-base job built it; `ccflags` without the option (the control) | 2,920 test files, 1,343,275 tests, 2,231 s. One file fails: `cpan/Test-Harness/t/source_handler.t` (tests 18 and 19 of 76 run, 82 planned) |
| Patch 6, perl built again from nothing | 1,323 s; all 162 compile lines carry the option; `perl -V:ccflags` has it |
| The tests again | 2,920 test files, 1,343,289 tests, 2,186 s. The same one file fails, the same way; no file fails only with the option, and none only without |

So the option changes no result of perl's tests. The one failing file
fails on perl as OpenBSD's source builds it here too; why was not looked
for (the tests ran as the build user, in the builder guest, under
emulation). The 14 tests more in the second run were not traced to their
files. The times are an emulator's and say nothing of the option's cost.
Not done: the rebuilt perl is not installed and not in a set, and nothing
of base that runs perl was tried with it.
