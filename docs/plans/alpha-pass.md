# Alpha pass

Written on 2026-12-02 on the branch `alpha`. It plans one fast pass through the whole [order of work](README.md), so that something called PukaraBSD boots under QEMU as soon as possible. It accepts the recommended option wherever a choice is open. Nothing here changes a decision in the [decision list](README.md); where the pass departs from one, the departure is listed below, as decision BN asks.

## Goal
An amd64 disk image that boots under QEMU to a login prompt on the serial console, where:
1. the running kernel was built from source in our own builder guest, with our patches, and says so;
2. everything installed was checked against a signature made with our (test) release key;
3. the installer's defaults follow the decisions that can be met today (nothing listening, disk encryption on);
4. a first version of each agent mechanism (cell, broker, egress proxy, snapshot store, load-time verification) exists in it, however small, and passes a smoke test.

**Done means:** one command, `scripts/alpha/boot-test.sh`, builds nothing, boots the image, runs the checks over the serial console and exits 0. A step that could not be done is reported by that script as skipped, with the reason; it is never reported as passed.

**Not goals:** real keys, real hardware, arm64 and riscv64, the sanitizer kernel and syzkaller (left out at the maintainer's instruction: "the difficult testing libraries"), a push to the repository host.

## Facts checked on 2026-12-02
- **The reference clone is not a release.** `openbsd-src/` at `5da2b32c6c` is 8.0-current. Decision B follows releases, so the alpha builds 8.0. In the clone, 8.0 is the commit before `91e6c7e78a8` ("8.0 -current development", 2026-09-30); the stable branch with its errata is not in the clone. The signed release tarballs (`sys.tar.gz`, `src.tar.gz`) are the source of record.
- **The sandbox cannot use hardware virtualization.** There is no `/dev/kvm` and the processor flags show neither `vmx` nor `svm`. QEMU runs there by emulation only, which is roughly ten to thirty times slower (an estimate; not measured yet). 16 cores, 30 GB of memory and 346 GB of disk are available.
- **Nothing is installed yet.** QEMU, a UEFI firmware build (OVMF), a software TPM, `signify-openbsd`, `sbsigntool`, Rust 1.100 and `expect` are all offered by the package repositories the sandbox may reach.
- **Every OpenBSD mirror is blocked,** pending an approval on the host (`cdn.openbsd.org`, `ftp.openbsd.org` and seven others answered "Approval required"). The release image, the source tarballs and the packages all come from there. This is the one thing the pass cannot get past alone.
- **The release key is already here by a second route.** `openbsd-src/etc/signify/openbsd-80-base.pub` came through the Git mirror, so a download from the mirror is checked against a key that did not travel with it.
- **The repository host is unreachable for Git** until a token is minted. Nothing in the pass needs it, since nothing is pushed.
- **The kernel build is not reproducible as shipped.** `sys/conf/newvers.sh` embeds user, host, directory and date, and `sys/arch/amd64/conf/Makefile.amd64` links in an order made random by `sort -R` with a random gap (`makegap.sh`). The alpha has to fix the first and make the second repeatable from a stated seed before two builds can be compared.
- **The installer already supports what is needed:** unattended installs from a response file, a site set and an `install.site` script, and a question about encrypting the root disk (`distrib/miniroot/install.sub`).

## Stages
Each stage is a thin slice of one step of the order of work. "Check" is what the boot test or the stage's own script verifies.

| | Stage | What is built | Check | Left out |
|---|---|---|---|---|
| A0 | Workbench | `scripts/alpha/`; a git-ignored `build/` for downloads, images and test keys; the tools installed | The 8.0 install image and source tarballs verify against `openbsd-80-base.pub` | |
| A1 | Builder guest (X) | An unattended install of unmodified 8.0 into a disk image, serial console only, no network after the install; source handed over on a second disk | The guest boots and reports 8.0 | Dedicated hardware |
| A2 | Rebuild (step 1) | The 8.0 kernel built twice from the verified source with our patch set (repeatable `vers.c`, repeatable link order, our name in the version string) | Both builds give the same hash; the build log is kept | The whole userland, (answer 1) |
| A3 | Signing (step 2) | A test release key made with `signify`; a signed manifest over our kernel and sets that names its algorithm and key (AI); a first draft of the manifest format in `docs/specs/` | The installer refuses a set whose hash is wrong | Real keys, the offline root, the key plan (AA) |
| A4 | Tests (step 3) | The cheap gates only: the mitigation check (suggestion S1), the setuid inventory (S2), a listening-socket check | Each runs in the boot test | KASAN, syzkaller, driver harnesses |
| A5 | Cells and services (step 4) | A cell label in the kernel that is inherited and cannot be dropped, with the signal and process-visibility rules; and in Rust, with the standard library only, a broker (typed operations, BF; hash-chained journal, BG; counted approvals checked with `ssh-keygen -Y verify`), a default-deny egress proxy, and a chunk store for snapshots (P) | A process in a cell cannot signal or see one outside; the broker refuses a replayed or over-count approval; the journal detects a changed line; the proxy refuses an unlisted host | Accounting (T) beyond a process count; VM cells (V); FIDO2 tokens (software keys stand in) |
| A6 | Load-time verification (step 5) | The kernel refuses to execute a file on a system path whose hash is not in a list loaded once in early boot from the signed manifest | A changed copy of a base binary does not run | Signed relinking (U needs a TPM driver that does not exist); interpreters (BR) |
| A7 | Verified boot (step 6) | UEFI Secure Boot in the guest with our own test keys enrolled and nobody else's (AD); the bootloader signed with an RSA key of 3072 bits (the first test decision BE asks for) | The guest boots with Secure Boot on; an unsigned bootloader is refused | The bootloader verifying the kernel; measured boot; the TPM |
| A8 | Installer (step 7) | A response file, a site set and `install.site` carrying our defaults: both `sshd` instances off (AG), nothing listening, the root disk encrypted (AF), our sets verified before they are unpacked (AI) | The image installs unattended and the boot test passes on it | First-boot key enrolment (AJ, Q) |
| A9 | Write-up | `docs/research/alpha-pass-report.md`: what was learned, what went wrong, security concerns the plans do not cover yet, and features to add early | | |

A stage that fails does not stop the pass: the reason is recorded, the boot test reports it as skipped, and the next stage starts. The image must boot at every point from A2 on.

## Defaults taken
The maintainer's instruction is to accept every default. For the pass that means:
- **Release and architecture:** OpenBSD 8.0, amd64 (decision B; the builder of decision X is amd64).
- **Name:** `uname -s` stays `OpenBSD`, because build systems and packages test it; the kernel version string, the login banner and `/etc/motd` say PukaraBSD and name the OpenBSD release underneath. Changing the system name is a decision for later.
- **Open choices:** wherever a stage meets one of the open choices in the [decision list](README.md) or a finding of the [second audit](second-audit.md), it takes the option listed first, and the write-up lists each one taken. This does not decide them: they stay open in the list until the maintainer decides.
- **Relinking:** switched off in the alpha image (kernel, libraries and the twelve executables). Decision U cannot be met without a TPM driver, and a relinked file would fail load-time verification. This is option 3 of decision U, which was rejected; it is a departure, listed below.
- **Keys:** test keys only, generated in `build/`, never committed, each marked as a test key in its comment. Decision BD already says boot-chain work uses test keys until a token can be bought.
- **Rust:** the compiler from OpenBSD's own package, used inside the guest; no third-party crates, so nothing to vendor yet (W).
- **Commits:** small, signed off, on `alpha` only, not pushed. Commits made in the sandbox are not cryptographically signed.

## Departures from recorded decisions
| Decision | What it says | What the alpha does |
|---|---|---|
| AO, BT | Specifications before code; models for the cell rules and the approval protocol | Short draft specifications are written beside the code; no models |
| AN | Each step starts when the one before works | Thin slices of every step, in order, none finished |
| N | A reproducible rebuild of a whole release | The kernel only (answer 1) |
| I, J | Sanitizer kernel and syzkaller before cells | Left out at the maintainer's instruction |
| BP | A protection reaches every tier-1 architecture at once | amd64 only |
| U, BA, BW | Signed relinking with the machine's TPM key | No relinking at all |
| AJ, Q | FIDO2 keys with a PIN and a touch | Software Ed25519 keys in tests |
| Z, AZ | Review of changes to the trusted base, a day's wait, an uninvolved agent | Not applied to prototype code, which is never merged as it is (answer 4); applied in full to anything that is |
| Plans 07, 26 | Default mounts `nosuid,nodev,noexec` where applicable (`/tmp`, `/home`, `/var`); `/home` stays `noexec,nosuid,nodev` | The installer's automatic layout: `/tmp`, `/home`, `/var`, `/usr/obj` and `/usr/src` are `nodev,nosuid` but not `noexec`, because the tests and the boot test run files from `/tmp` and the workspace file system of decision AB does not exist yet |

## Answers of the maintainer (2026-12-02)
The four questions this plan asked were answered the same day; each answer is the option that was listed first. They settle how the alpha is run, not anything in the decision list.

**1. Where the QEMU guests run: in the sandbox, by emulation.** The scripts use hardware virtualization by themselves where it exists. For: the pass runs unattended and the agent can repeat it; nothing new runs on the machine that holds the maintainer's keys; the same scripts run fast later on a real builder. Against: slow, so only the kernel is rebuilt from source and the userland comes from the signed 8.0 sets; the maintainer approves `cdn.openbsd.org` once on the host. Not taken: the same plus one full-release rebuild started by the maintainer on the host (step 1 met as written, but a QEMU guest on the host); everything on the host (fastest machine time, but every step waits for a person).

**2. How OpenBSD's source enters this repository: a patch series over a pinned release.** `patches/` holds our changes; a lock file names the release and the hashes of its tarballs; a script verifies, unpacks and applies. For: the repository stays small; a reviewer reads exactly our divergence; a release merge is the series applied again. Against: awkward for large kernel work; no upstream history in the repository. Not taken: importing the 8.0 tree (about a hundred thousand files in one commit that nobody can review); a second repository for the tree (a second repository to protect before any code exists). This answer is for the alpha. Whether the project keeps this form is a decision for the list, to be put when the write-up is read.

**3. How far the alpha goes into the kernel: a thin slice of every step, small kernel prototypes included** (the cell label, the load-time check). For: the whole chain runs end to end, which is what finds the problems the plans cannot. Against: kernel code written without a specification or a model, to be thrown away; the longest of the three. Not taken: userland prototypes only; boot only.

**4. What the `alpha` branch is: mixed.** Build, signing and test scripts are meant to be merged after review. Kernel, broker, proxy and snapshot code is a prototype that is never merged as it is: each piece is written again under decisions AO, Z and AZ. For: the tooling is not written twice; the review rules for the trusted base stay whole. Against: the prototypes are written again. Not taken: all of it a prototype; the start of the real tree. So that the two kinds cannot be confused, prototype code lives under `prototype/` and `patches/prototype/`, and every file there says in its first lines that it is not to be merged.

## Risks
- **Emulation speed.** If a kernel build in the emulated guest takes more than a few hours, A2 falls back to building once and comparing object files of a partial second build, and says so.
- **Mirror access.** If the approval does not come, the pass stops at A0 and the remaining stages are written and tested as far as they can be without a guest.
- **A kernel prototype that does not boot.** The unmodified rebuilt kernel is kept as `bsd.base` in the image, and the boot test falls back to it and reports the prototype as failed.
- **Secure Boot with the OpenBSD bootloader** has not been tried by this project. If the firmware refuses it for a reason other than the signature, A7 is recorded as failed with the firmware's message.

## Status (2026-12-02)
| | Stage | Status | Check, and what it showed | Commits |
|---|---|---|---|---|
| A0 | Workbench | done | The 8.0 install image and source tarballs verified against `openbsd-80-base.pub` and were locked; the refusal paths are untested | 24cc6c1, 46a1fcf |
| A1 | Builder guest (X) | done | Unmodified 8.0 installed unattended under emulation in 284 s, with no network device; every later build ran in it | 6a14f53, 46a1fcf |
| A2 | Rebuild (step 1) | done | Two trees under two host names gave the same kernel, SHA-256 `c3e8cd86…`, with all 2485 objects identical | 6a14f53, bdcea77 |
| A3 | Signing (step 2) | done in part | With one byte of the site set changed, the installer stopped ("Checksum test for site80.tgz failed. PukaraBSD installs no unverified set.") and unpacked nothing; the signed bytes do not yet name the algorithm and key (AI) | 46a1fcf, dbbc47c, 4a0f31d, cfb3bc4, bfec02e, fa9bb41 |
| A4 | Tests (step 3) | done in part | The set-ID, listening, sysctl and immutable-file gates pass in the boot test; the mitigation check (S1) runs at release assembly and only reports | 46a1fcf, dbbc47c, 80f16c6, d3a0cf5 |
| A5 | Cells and services (step 4) | done | `cells-test.sh` (37 checks) and the broker, egress-proxy and snapshot-store smoke tests pass on the image | e22b288, 8e219d7, 501860c, d48b5b1, d028b6f, 22de8b1, cccd7d5, 4d45159, 3d47d5f, e14e27b |
| A6 | Load-time verification (step 5) | done in part | Under enforce a changed copy of `/bin/echo` did not run and `vexec-test.sh` (23 checks) passed; the list is loaded late, by `rc.securelevel`, not in early boot | e22b288, 8e219d7, 80f16c6, 501860c |
| A7 | Verified boot (step 6) | done | With only our test keys enrolled, the firmware refused the unsigned loader ("Access Denied") and started the signed one | 46a1fcf, dbbc47c, d3a0cf5 |
| A8 | Installer (step 7) | done | The image installs unattended (encrypted root, `sshd` off, nothing listening, every set verified) and the boot test passes on it | 80f16c6, cfb3bc4, bfec02e, fa9bb41 |
| A9 | Write-up | done | The plan sets no check; the write-up is [alpha-pass-report.md](../research/alpha-pass-report.md) | |

The done means is met: `scripts/alpha/boot-test.sh` exited 0 with all 17 steps passed in run 20261202T145350Z, and again, after the image was raised to securelevel 2 (d8328bf), in run 20261202T151808Z.

Write-up: [../research/alpha-pass-report.md](../research/alpha-pass-report.md).
