# Signed manifest format

Draft written during the alpha pass on 2026-12-02, beside prototype code; not yet reviewed under decision Z. It describes what the prototype does and what the design still needs.

## Purpose
Decision AO names "the signed manifest format" as one of six interfaces to specify. The manifest is the signed statement of what a release contains: the installer checks every set against it before unpacking (plan 14, stage 2), and later stages hang off it. Decision AI requires every signed object to name its algorithm and its key. This draft records the alpha's format exactly, says where it falls short of AI and of the second audit, and proposes the format the design needs.

## Scope
In scope: the release directory that `scripts/alpha/make-release.py` writes, its `SHA256` and `SHA256.sig`, the test release key, and how OpenBSD's installer checks them. Also how we check OpenBSD's own signed lists on the way in (`scripts/alpha/fetch-release.sh`). `make-release.py` was being changed while this was written; the draft follows its working copy as read on 2026-12-02.

Out of scope: the list the kernel checks executables against, which has its own draft ([load-time-verification-list.md](load-time-verification-list.md)) although it is signed with the same key; the Secure Boot signature on the boot loader, which is an Authenticode signature inside the PE file made with `sbsign` and checked by the firmware, not by our code (decisions AD, BD, BE; plan 14); the machine-signed record (decisions U, BA, BW); package lists (decision BS).

## Terms
- **Release directory.** `build/release/` as `make-release.py` leaves it.
- **Set directory.** `build/release/8.0/amd64/`: the files the installer fetches.
- **Manifest.** The file `SHA256` in the set directory.
- **Signed manifest.** `SHA256.sig`: the manifest with a signify signature embedded in front of it.
- **Release key.** The signify key pair that signs the manifest. In the alpha it is the test key `pukara-test-release` from `scripts/alpha/make-test-keys.sh`.
- **Upstream lock.** `upstream/SHA256.lock` in this repository: the hashes of OpenBSD files we accepted, one `HEX  8.0/amd64/NAME` line each.

## What the alpha release directory contains
| Path under `build/release/` | What it is | Covered by `SHA256` |
|---|---|---|
| `8.0/amd64/base80.tgz`, `man80.tgz` | OpenBSD's sets, byte for byte; checked against the upstream lock before they are copied | yes |
| `8.0/amd64/site80.tgz` | Everything PukaraBSD adds or replaces, built here as a ustar archive with fixed owners, fixed time (`PUKARA_SOURCE_DATE_EPOCH`), sorted names, and gzip with stored blocks and no name or time, so that its bytes depend on its content only | yes |
| `8.0/amd64/bsd` | The rebuilt kernel without prototype patches; `install.site` renames the installed copy to `/bsd.base` | yes |
| `8.0/amd64/bsd.mp` | The kernel the image runs (`--kernel`) | yes |
| `8.0/amd64/bsd.rd` | The install kernel (`--ramdisk`) | yes |
| `8.0/amd64/SHA256`, `SHA256.sig` | The manifest and the signed manifest | no |
| `efi/BOOTX64.EFI` | OpenBSD's boot loader signed for Secure Boot with the test `db` key (RSA 3072, SHA-256) | no; its copy at `/usr/mdec/BOOTX64.EFI` inside `site80.tgz` is |
| `efi/BOOTX64.unsigned.EFI` | The same loader before signing | no |
| `report/` | Gate results and build facts (`summary.txt`, `setuid.list`, `mitigations.txt`, `provenance.txt` with the Git state, `vexec.manifest` and its signature, and others) | no |

The set directory has no `INSTALL.amd64` and no `BUILDINFO`, which OpenBSD's own directory has. The installer asks "INSTALL.amd64 not found. Use sets found here anyway?" (`install_files`), so an unattended install needs that answer in its response file.

`site80.tgz` also carries `/etc/pukara/release`, a `key=value` file naming the OpenBSD release, the source commit given with `--source-commit`, the epoch and the SHA-256 of both kernels. It is covered by the manifest only as part of the set, and nothing reads it to verify anything.

## The alpha format, exactly
### `SHA256`
1. Encoding: ASCII. Line ending: LF (0x0A). No CR, no blank lines, no header, no comments. The last line ends with LF.
2. One line for each of the six sets: `base80.tgz`, `bsd`, `bsd.mp`, `bsd.rd`, `man80.tgz`, `site80.tgz`. `make-release.py` stops if the set directory holds anything else before the list is written, or anything besides the six, `SHA256` and `SHA256.sig` after it is signed.
3. Each line is `SHA256 (` NAME `) = ` HEX LF, where NAME is the bare file name (no directory part) and HEX is the SHA-256 of the file's bytes as 64 lowercase hexadecimal digits.
4. Lines are in the order of Python's `sorted()` over the names: by code point, which for these ASCII names is byte order (`base80.tgz`, `bsd`, `bsd.mp`, `bsd.rd`, `man80.tgz`, `site80.tgz`).

This is OpenBSD's own format, so OpenBSD's installer reads it unchanged.

### `SHA256.sig`
Written by `signify -S -e -s pukara-test-release.sec -m SHA256 -x SHA256.sig`. Byte layout (signify, `usr.bin/signify/signify.c`):
1. Line 1: `untrusted comment: verify with pukara-test-release.pub` LF. signify writes this comment itself from the name of the secret key file.
2. Line 2: Base64 of 74 bytes, then LF. The 74 bytes are `Ed` (2 bytes, the algorithm tag), the key number (8 random bytes fixed when the key was made) and the Ed25519 signature (64 bytes).
3. Then the bytes of `SHA256`, unchanged.

The Ed25519 signature covers the bytes of `SHA256` only. The comment, the algorithm tag and the key number are not signed. A verifier checks that the tag is `Ed` and that the key number equals the one in the public key, then checks the signature. `make-release.py` then verifies the result as the installer does (`signify -V -q -e -p pukara-test-release.pub`, the message written out) and stops unless the message is byte-identical to `SHA256`.

### The test release key
`make-test-keys.sh` makes it with `signify -G -n -c "PukaraBSD TEST release key - not for any release"`: Ed25519, no passphrase, in `build/test-keys/`, which git ignores, mode 600. The public half enters `site80.tgz` as `/etc/signify/pukara-test-release.pub`. The same key also signs the load-time verification list.

## How OpenBSD's lists are checked on the way in
`fetch-release.sh` accepts an OpenBSD file only if (1) its SHA-256 is on a `SHA256 (NAME) = HEX` line of an `SHA256.sig` that verifies under `upstream/openbsd-80-base.pub`, a key that reached us through the Git mirror and not with the download, and (2) the hash equals the file's line in the upstream lock, where one exists. The first accepted download adds the line. Both `SHA256.sig` files are locked by the hash of the whole file as well. A file that fails is deleted. `make-release.py` checks `base80.tgz` and `man80.tgz` against the lock once more before copying them. OpenBSD's signature does not travel with our release: the link from OpenBSD's key to our signature is the lock file in this repository.

## How the installer checks a release
OpenBSD's installer, unchanged except for the key, see below (`distrib/miniroot/install.sub`, function `install_files`, which `install_sets` reaches through the function for the chosen source, such as `install_disk` or `install_http`):
1. If `SHA256.sig` is not among the files in the source directory, the issue "Directory does not contain SHA256.sig" is recorded and nothing is checked.
2. It fetches `SHA256.sig` and runs `signify -Vep $PUB_KEY -x SHA256.sig -m /tmp/SHA256`, which writes the verified manifest to `/tmp/SHA256`. `PUB_KEY` is `/etc/signify/openbsd-80-base.pub` in the ramdisk (in the "bsd.rd only" upgrade case, `/mnt/etc/signify/openbsd-81-base.pub` on the target disk).
3. For each selected set it computes the SHA-256 while fetching and looks for the exact line `SHA256 (NAME) = HEX` in `/tmp/SHA256` with `fgrep -qx`. It does not run `sha256 -c` or `signify -C`.
4. Only selected sets are checked. A listed file that is not selected is ignored.
5. It keeps the verified manifest as `/var/db/installed.SHA256`, and writes `/var/db/kernel.SHA256` for `/bsd`. `install.site` writes that file again after it has put the patched kernel at `/bsd`.

For our release to verify, the ramdisk must trust our key. `scripts/alpha/make-ramdisk.sh` with `scripts/alpha/jobs/ramdisk.sh`, being written by another agent on 2026-12-02 and not yet committed, does this in the builder guest: it removes every `openbsd-*.pub` from the ramdisk's `/etc/signify`, puts `pukara-test-release.pub` there, and changes both `PUB_KEY` assignments of `install.sub`, the default and the "bsd.rd only" upgrade, to that file. The upgrade case then no longer reads a key from the disk being upgraded. Since then the ramdisk is put into the project's own install kernel, built first with `build-kernel.sh --config RAMDISK_CD` (patches 0004 and 0007); the programs inside the ramdisk are still OpenBSD's binaries.

## Rules of the alpha format
Each is a testable statement about a release directory made by `make-release.py`.
1. `SHA256` has exactly one line for each file of the set directory other than `SHA256` and `SHA256.sig`, and no other line.
2. Every line matches `^SHA256 \([^/)]+\) = [0-9a-f]{64}$` and ends with LF.
3. The lines are in strictly increasing byte order of NAME.
4. For every line, the SHA-256 of the named file equals HEX.
5. `signify -V -e -p pukara-test-release.pub -x SHA256.sig -m OUT` succeeds and OUT is byte-identical to `SHA256`.
6. The SHA-256 of `base80.tgz` and `man80.tgz` equals their lines in `upstream/SHA256.lock`.
7. Building twice from the same inputs gives the same `site80.tgz` (fixed owner, time, order and gzip header).
8. The installer, with our key as `PUB_KEY`, installs no selected set whose hash is not on a verified line, unless someone answers "yes" to "Continue anyway?" or "Continue without verification?".

## Errors and what happens
| Where | Error | What happens |
|---|---|---|
| `make-release.py` | an upstream set differs from the lock | stops; nothing is signed |
| `make-release.py` | a test key or an input file is missing | stops |
| `make-release.py` | signify fails to sign, the fresh signature does not verify, or the verified message differs from `SHA256` | stops |
| `make-release.py` | the set directory holds a file that is not one of the six sets | stops |
| installer | no `SHA256.sig`, a signature that fails, or a set left unverified | asks "... Continue without verification?", default no; unattended, it takes the answer from the response file |
| installer | a selected set has no line in the manifest | asks "Checksum test for NAME failed. Continue anyway?", like a wrong hash |
| installer | a set's hash differs from its line | asks "Checksum test for NAME failed. Continue anyway?", default no |
| `sysupgrade` on an installed system | the comment does not name `openbsd-NN-base.pub` | stops with "Invalid SHA256.sig file", so it refuses our release |

## Where the alpha falls short
1. **The algorithm and the key are not named in signed content.** Decision AI asks that every signed object name its algorithm and its key. The comment of `make-release.py` says the signature names its key in its comment, but that comment is untrusted by name and unsigned, and so are the tag `Ed` and the key number. This is the format the alpha plan's stage A3 asks to go beyond, and it does not yet.
2. **No purpose.** The same key signs this manifest and the load-time verification list, and both use the same line format. Nothing in the signed bytes says which one a file is meant to be. The first two lines of `SHA256.sig` are themselves a valid detached signature over `SHA256`, so the release manifest verifies where the verification list is expected (load-time draft, open question 1).
3. **No release number, date or expiry.** Any older manifest signed with the same key verifies (finding 3).
4. **No chain to a root.** One bare key, no offline root, no short-lived release key (decision AA, finding 6). signify keys carry no certificate.
5. **The installer can be told to go on.** Every failure is a question, and a response file can answer "yes" (finding 5).
6. **The installer's anchor is a file in the ramdisk.** With `make-ramdisk.sh` it is our key in both cases, which closes the read from the disk being upgraded (finding 5). But `bsd.rd` itself is checked by nothing before it runs: the boot loader verifies no kernel (plan 14), so whoever can replace `bsd.rd` on the disk chooses the installer's key.
7. **OpenBSD's keys stay trusted on the installed system.** `base80.tgz` installs OpenBSD's public keys in `/etc/signify`, and `signify -V` without `-p` takes the key the comment names from there. `syspatch`, `sysupgrade`, `fw_update` and `pkg_add` keep trusting OpenBSD (finding 12). `install.site` deletes `/etc/rc.firsttime` so that the first boot runs neither `fw_update` nor `syspatch -c`; nothing else stops them.
8. **Nothing checks the kernels after installation.** The boot loader verifies nothing (plan 14); stage A7 signs only the loader.
9. **Signing happens on the development machine** with keys that have no passphrase. Decision X forbids release keys on the builder; these are test keys, and decision BD says boot-chain work uses test keys until a token can be bought.

## The format the design needs
What the decisions and findings ask the manifest to carry, whatever the container:
- a format identifier and version, and a **purpose** (for example "release sets"), so that one signed object cannot stand in for another;
- the release name, the architecture and a **release sequence number** that only rises (finding 3, option 1);
- the **algorithm** of the signature and the **identifier of the release key**, inside the signed bytes (decision AI);
- the release key's own certificate, signed by the offline root, with its validity (decision AA; finding 6, option 1);
- for each entry: name, hash algorithm, hash, size, and a class (kernel, set, boot loader, host data such as firmware; finding 12);
- the hash of the load-time verification list, so that one signature covers both (open question 3);
- the list of algorithms verifiers accept, as part of the signed release (decision AI).

Rules the design adds: the verifier is the stage already verified (installer, updater, boot loader) and uses a key built into it, never one read from the disk it is installing; there is no way to continue unverified; a verifier refuses an algorithm not on its list, a lower sequence number than its floor, and any entry or header field it does not know.

## Open questions
**1. The container.**
1. **A format of our own: a short text header and the entries, then a signature block whose signed bytes include the header with algorithm, key identifier and purpose (recommended).** For: meets decision AI exactly, including replacing an algorithm without a new format; one small parser shared by installer, updater and boot loader. Against: new code in the most sensitive stages; OpenBSD's installer must change to use it (decision AP allows changes the decisions require).
2. **Keep signify's embedded form and put the header as signed lines inside the message.** For: signify and the installer's line check stay as they are; header lines are ignored by `fgrep -qx`. Against: signify verifies Ed25519 only and its tag stays unsigned, so a new algorithm still means a new container, which AI's "no change of format" rules out; `signify -C` refuses lines it cannot parse.
3. **OpenSSH's signature format (`ssh-keygen -Y sign`) with a namespace, and OpenSSH certificates for the root.** For: in base already; signs the namespace and the hash algorithm; has key identifiers and validity periods; the broker prototype already verifies with it. Against: a larger parser for a boot loader; the namespace is a free string that we would have to fix ourselves.

**2. How many levels of key.** Finding 6 has the options: three levels with an offline root that signs one release key per release (recommended there); two levels, the release key as root; root and firmware-link key on one token. A format with a certificate block serves the first two.

**3. One signed object or several.**
1. **One release manifest that lists the sets and carries the hash of the load-time verification list and of the package lists (recommended).** For: one signature and one sequence number to check; the lists cannot be mixed across releases. Against: a change to any list needs a new manifest.
2. **Separate signed objects, each with its own purpose and number.** For: each can change alone. Against: more floors to keep and more ways to combine old and new.
3. **The manifest lists every file of every set** (plan 14, stage 1 "every base file"). For: the installer can check files, not only archives. Against: tens of thousands of lines for the installer and boot loader to parse.

**4. Whether OpenBSD's own signature travels with the release.**
1. **Yes: OpenBSD's `SHA256.sig` for the unchanged sets ships in the release, and our manifest covers it (recommended).** For: anyone can check that `base80.tgz` is OpenBSD's own, without our repository (decision N's reproducibility claim becomes checkable). Against: two keys to explain; a verifier must not take OpenBSD's key as an anchor for anything else.
2. **No: the upstream lock stays in the source repository only.** For: simpler. Against: the claim "unchanged OpenBSD set" rests on our word.

## References
Decisions AA, AD, AI (revised by BV), AO, AP, BD, BE, N, B, X ([decision list](../plans/README.md)); [plan 14](../plans/14-boot-chain.md) (stages under decision U, signing keys); [plan 15](../plans/15-packages-updates.md); [plan 23](../plans/23-build-release.md) (key plan, transparency log); [second audit](../plans/second-audit.md), findings 3 to 7 and 12; [alpha plan](../plans/alpha-pass.md), stage A3. Code: `scripts/alpha/make-release.py`, `scripts/alpha/make-test-keys.sh`, `scripts/alpha/fetch-release.sh`, `scripts/alpha/site/install.site`, `upstream/SHA256.lock`; OpenBSD 8.0 `distrib/miniroot/install.sub` (`install_files`, `install_sets`), `usr.bin/signify/signify.c`, `usr.sbin/sysupgrade/sysupgrade.sh`.
