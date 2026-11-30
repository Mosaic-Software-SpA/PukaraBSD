# Scope survey of the OpenBSD and NetBSD trees

Measured 2026-11-30 from the local clones in this repository:
[`openbsd/src` at `5da2b32c6c`](https://github.com/openbsd/src/tree/5da2b32c6c831b22e0ebcca32dd58184789e4fc9)
(249,299 commits since 1995-10-18) and
[`NetBSD/src` at `33d804b385`](https://github.com/NetBSD/src/tree/33d804b38502331508feff70bf2a40da82dd1ea7)
(317,742 commits since 1992-07-13).

**Method and limits.** Line counts are raw `wc -l` over tracked `.c .h .S .s .cc
.cpp .y .l` files, so they include comments, blanks and generated register
headers. Commit counts use committer dates. "Bug-class commits" are commit
messages matching a keyword list (use-after-free, double free, overflow,
out-of-bounds, off-by-one, NULL dereference, uninitialized, leak, race
condition, CVE, and similar). That is a noisy indicator: it misses quiet fixes
and counts non-security bugs. No commit was read individually except those
linked below.

## Size

| | OpenBSD | NetBSD |
|---|---|---|
| Tracked files | 87,164 | 206,603 |
| Source lines, total | 24.7 M | 54.7 M |
| Imported toolchain and third-party userland | 11.2 M (`gnu/`: LLVM, GCC, two binutils, Perl) | 41.5 M (`external/` 37.2 M, `crypto/` 4.3 M) |
| Kernel tree (`sys/`) | 10.0 M | 10.7 M |
| of which imported Linux graphics (DRM) | 6.8 M (1.5 M in `.c` files) | 3.2 M (`sys/external/bsd/drm2`) |
| of which other drivers (`sys/dev`) | 2.0 M | 2.3 M |
| of which machine-dependent (`sys/arch`) | 0.69 M, 19 ports | 2.5 M, about 75 directories |
| Core kernel (kern, uvm, net*, ufs, nfs, crypto, sys) | about 0.5 M | about 1.0 M, plus 0.25 M `sys/compat` |
| Native userland and libraries | about 3.0 M | about 1.6 M |
| Tests | `regress/`: 21,625 files, 0.30 M lines | `tests/`: 4,012 files, 0.49 M lines |

Largest native OpenBSD pieces: libcrypto 226 k, unbound 200 k, libc 161 k,
ssh 152 k, tmux 111 k, nsd 87 k, libssl 51 k, smtpd 47 k, bgpd 46 k, vmd 32 k.

The part of OpenBSD that OpenBSD developers wrote and audit themselves is
roughly 6.7 M lines; the core kernel is about 0.5 M. Everything else is
imported and tracked: the toolchain, DRM, Perl, firmware tables.

## Interface surface

| | OpenBSD | NetBSD |
|---|---|---|
| System calls | 220 live (100 marked `NOLOCK`), 129 retired slots | about 444 entries including compat |
| `ioctl` command definitions in `sys/` | 1,054 | 2,041 |
| Driver declarations | 1,165 `cfdriver` | 3,135 `CFATTACH/CFDRIVER_DECL` |
| Manual pages | 3,794 | 8,500 |
| Program directories (bin, sbin, usr.bin, usr.sbin, libexec) | 485 | not counted |

OpenBSD: 561 userland source files call `pledge()` and 139 call `unveil()`.
NetBSD carries features that the plans exclude or restrict: 420 loadable kernel
module directories (plan 02 bans modules), binary-compat layers for Linux,
FreeBSD, SunOS and Ultrix, 18 filesystems under `sys/fs`, and 0.40 M lines of
CDDL code (ZFS, DTrace; excluded by `licensing.md`). It also has things the
plans want: rump, veriexec, kernel sanitizers, and `kauth` with 480
authorization call sites.

## People and rate of change

| | OpenBSD | NetBSD |
|---|---|---|
| Commits, last 12 months | 7,061 | 4,805 |
| Distinct committers, last 12 months | 88 | 89 |
| Committers producing half the commits | 5 | 6 |
| Committers producing 90 % | 32 | 27 |
| Commits per year, 2016 to 2026 | 5,300 to 9,500 | 4,000 to 11,500 |

NetBSD's 2020-2021 peak is mostly one developer's lint and make work (5,406
commits), so the later drop is not a sign of decline.

Busiest OpenBSD areas in the last 12 months (commits touching the area):
`sys/dev` 1,516, tmux 967, ssh 489, `sys/arch` 365, rpki-client 340,
libcrypto 247, `sys/kern` 216. DRM alone took 834 commits and tracks
[Linux 6.18.16](https://github.com/openbsd/src/commit/a976b8e2552842539d97ebec5e2b4bea6b574522).
LLVM was last updated to
[22.1.8](https://github.com/openbsd/src/commit/857d957b5c307937f241459c6671c7b4d0f6c048)
in August 2026. NetBSD's busiest: `sys/arch` 1,283, `sys/dev` 575,
`sys/kern` 253.

## How far the two trees have diverged

- `sys/kern`: 73 file names in common, out of 109 (OpenBSD) and 231 (NetBSD).
- `sys/dev` outside DRM: 578 `.c` file names in common, out of 1,178 and 1,839.

Names in common are an upper bound on shared code. The trees forked in 1995
and differ in locking, autoconf details, memory allocation and mbuf APIs, so a
NetBSD driver is a port, not a copy.

## Bug-fix load

Bug-class commits per year (keyword indicator):

| Year | 2016 | 2017 | 2018 | 2019 | 2020 | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 to Nov |
|---|---|---|---|---|---|---|---|---|---|---|---|
| OpenBSD | 158 | 175 | 131 | 125 | 141 | 128 | 144 | 138 | 184 | 119 | 292 |
| NetBSD | 149 | 151 | 197 | 188 | 157 | 171 | 81 | 97 | 135 | 58 | 129 |

Where they landed since 2021:

- **OpenBSD:** `sys/dev` 297 (229 of them `sys/dev/pci`, where DRM lives),
  libcrypto 97, ssh 50, `sys/net` 46, `sys/arch` 38, tmux 32, `sys/kern` 31,
  libexpat 25, vmd 23, rpki-client 20, `sys/netinet` 19.
- **NetBSD:** spread thinly; in the kernel, `sys/external/bsd` 42, `sys/net` 38,
  `sys/kern` 32, `sys/dev/pci` 13.

By class since 2021 (single-keyword matches, overlapping): overflow and
out-of-bounds 440 / 478, use-after-free 121 / 79, double free 66 / 35,
uninitialized or disclosure 173 / 113, NULL dereference 127 / 70, commits
citing a CVE 69 / 79 (OpenBSD / NetBSD).

**OpenBSD's 2026 count is about double its ten-year norm.** The rise starts in
May (6, 10, 22, 19 commits from January to April, then 25 to 50 a month). The
largest share is DRM (72 commits in `sys/dev`, 69 authored by one developer),
then tmux, ssh, `sys/kern`, `sys/net`, libcrypto and libexpat. Commit messages
in this set credit outside reporters including Trail of Bits, ACTS, OpenAI and
Anthropic. Two examples:

- [`443dd5519a`](https://github.com/openbsd/src/commit/443dd5519a128d63a206302f7338eaef025b8076)
  (2026-04-15): a process-group pointer race in fork, described in the commit
  as exploited by "a very complicated AI-generated attack"; shipped as errata
  7.7/037 and 7.8/031.
- [`b0b2b1ffe9`](https://github.com/openbsd/src/commit/b0b2b1ffe9fdfbc83a3f863d866a44044d883aea)
  (2026-11-10): pty-master ioctls that led to a use-after-free. The commit says
  the reporter's proposed patch missed the root cause.

The cause of the rise was not established here; the reporter credits are a
lead, not proof.

## Cost of a mitigation: pledge as a yardstick

`pledge` was named on
[2015-10-09](https://github.com/openbsd/src/commit/df174574d401c5c122a73e20e0b23ac91a73c4b1).
Commits mentioning it: 526 in the remaining twelve weeks of 2015, then 135
(2016), 90 (2017), 106 (2018), about 20 a year around 2020-2023, and 98 in
2026. One mechanism took hundreds of commits across the whole userland to roll
out and still needs upkeep eleven years later.

## What this means for nouveauBSD

1. **A fork is a tracking commitment before it is a design.** Staying current
   with one upstream means triaging about 20 commits a day (OpenBSD) or 13
   (NetBSD); both is about 12,000 a year. Each tree is kept going by roughly
   90 committers, with 5 or 6 doing half the work.
2. **Most of the code is imported, and that is where the fix load is.** DRM is
   two-thirds of OpenBSD's kernel tree and the largest single source of
   bug-class commits. Plan 16's tiers need an explicit DRM decision: track it,
   confine it, or leave graphics out of tier 1.
3. **The toolchain is larger than the operating system.** `gnu/` is 11.2 M
   lines, and plan 06's hardening patches must be re-applied at each LLVM
   update.
4. **The auditable core is small.** About 0.5 M lines of core kernel and 3 M of
   native userland is a tractable target for the fuzzing and review rules in
   plans 02, 03 and 22, if the scope is held there.
5. **"NetBSD breadth" (plans 16 and 17) is the expensive direction.** It means
   porting drivers across 30 years of API divergence, and NetBSD's breadth
   comes with modules, compat layers and filesystems the plans reject.
6. **Fix volume is rising and reports now arrive from automated tooling.** Plan
   24 should size its response process for a multiple of the historical rate
   and should require root-cause review of submitted patches.
7. **Every new mechanism in plan 26 has a pledge-sized rollout cost.** Budget
   for the userland sweep and the long tail, not only the kernel change.
