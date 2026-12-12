# Trial: building OpenBSD 8.0's base for decisions FF and FI

TRIAL ONLY. Nothing here is part of the release; the alpha still installs
OpenBSD's own binary sets. Patches: `patches/base-trial/` (0001: FF, 0002:
FI, `job.sh`: the builder job). Numbers marked *estimate* come from no test.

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
  rule (24 times libc's time) said 6.8 hours and stopped the first run;
  that rule treats all code as library code built three times, so it is
  the upper bound. Run again without the rule, see part 3.
- The compiler alone: 3,950 C++ files at LLVMSupport's 4.3 s per file is
  4.7 hours; the built LLVM/clang/lld/lldb lines at its 9.7 s per 1000
  lines (about 3.5M of the 4.6M are built, *guess*) is 9.5 hours. **About
  5 to 9.5 hours**, *estimate*; a whole `make build` **about 8 to 12
  hours** here.

(Part 3 below.)
