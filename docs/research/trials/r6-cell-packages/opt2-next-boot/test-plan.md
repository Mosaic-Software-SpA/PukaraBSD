# R6, option 2: package lists taken in at the next boot only ("Keep BS")

Test plan, written before the implementation. Trial `r6-next-boot`, branch `trial/r6-next-boot`, made from the alpha commit `d48e75f`. The same test IDs are used for option 1 (`opt1-prelisted`, branch `trial/r6-prelisted`), so that the two can be compared test by test.

## The option, in the audit's words
Third audit, section 5:

> **R6. Cell packages without a reboot** (BS).
> 2. **Keep BS.** For: what may run never grows on a running system. Against: each new tool stops every agent.

Decision BS (plan 21, option 1, chosen 2026-12-01): "Each signed package carries its own list of hashes, signed with the package keys, and the kernel takes lists in only during early boot. Installing a package puts its list in place; its files can run from the next boot. For: the set of files that may run cannot grow on a running system, by any route; package lists are verified by the same early-boot code as the base manifest. Against: a reboot to add a tool." With refinement (a): "Entries that come from package lists are valid only for a process inside a cell."

Section 3, item 10: "**Every new tool waits for a reboot that stops every agent** (BS)."

## What it must achieve
1. A curated package installed on a running system at securelevel 2 does not run until the next boot, and runs from that boot on.
2. The kernel's table never changes on the running system (rule 4); package lists are taken in only when the base list is.
3. Nothing outside the curated set runs, at any boot, and nothing of it runs if it was changed, can still change, or is open for writing.
4. A failure fails closed: a package list that does not verify is not loaded, its files are refused, and the base list and the other package lists are still enforced.

## An important fact, and how this trial deals with it
The alpha's list is hash-only, with no class (host or cell-only), and in a cell nothing is checked (rule 15 of `load-time-verification-list.md`). So on the alpha:
- a package runs in a cell without any list entry at all, under either option, and refinement (a), "valid only in cells", has no effect yet;
- an entry of a package list, once loaded at boot, is valid in the host context too.

This trial therefore tests **the mechanism** where vexec does check, in the host context: signed package lists put in place at install time, refused until the next boot, taken in by `rc.securelevel` at that boot, the files then passing vexec. The class question is treated apart (test C1, and an analysis in the results). No kernel change is prototyped (reasons in the results: the class is the same question for both options, it needs checked cells, whose design is not specified, and the one kernel-build slot of the host is shared by every trial).

## Implementation under test (planned)
- `scripts/alpha/pkglist.py` (new, the same as in option 1): reads a verified OpenBSD package as data, without extracting or running anything: its packing list (`+CONTENTS`, `@sha` per file in base64) and its members. Each file's `@sha` must equal the SHA-256 of its bytes in the archive. A file is listed by the alpha's own rule (`runs_as_code` in `make-release.py`).
- `scripts/alpha/make-test-keys.sh`: a package test key, `pukara-test-pkg` (signify, no passphrase, a TEST key), apart from the release key.
- `scripts/alpha/make-release.py --package-lists DIR`: one list per package of the curated set, `build/release/package-lists/NAME.vexec`, signed with the package key (`NAME.vexec.sig`), in the base list's line format. The package files must equal their lines in `upstream/SHA256.lock`. The site set carries the package key's public half, `/etc/signify/pukara-test-pkg.pub`.
- Installing: `pkg_add`, then `chflags schg` on the package's files, then its signed list copied from the package disk into `/etc/pukara/packages.d/`. OpenBSD's packages carry no such list, so it travels beside the package ("side-car") instead of inside it: a recorded deviation.
- `scripts/alpha/site/etc/rc.securelevel`: after the base list, every `/etc/pukara/packages.d/*.vexec` is verified with the package key and loaded; then the mode is raised. A list that does not verify, or that the kernel refuses, is reported and skipped; the rest stays enforced.
- `scripts/alpha/boot-test.py`, step `vexec`: the kernel's count is compared with the distinct hashes of the base list and the package lists.
- `upstream/SHA256.lock`: the curated packages' hashes. `scripts/alpha/fetch-packages.py` also takes an exact file name (8.0 has two Pythons): shared with option 1.

## Environment
- The alpha image rebuilt from this branch: `make-release.py --package-lists` with the alpha's own kernel (`bsd.mp` `5b1a5000…`, unchanged), base kernel, ramdisk and userland, then `make-image.py all`. OpenBSD 8.0 amd64, Secure Boot with test keys, encrypted root, securelevel 2, vexec `enforce`; `/usr/local` mounted `wxallowed`; `/tmp`, `/var`, `/home` `noexec`.
- QEMU under TCG, guests under `vmslot`, 2 processors, 3G.
- **The curated set** (audit section 6.2, agent host): `codex crush git ripgrep jq python-3.14.7p0 go rust node` and their dependencies, 36 packages, 573 MB, fetched by `fetch-packages.py`, each checked against 8.0's signed package list; the same files as option 1.
- **A package outside the set:** `tree-0.62`: no signed list exists for it.
- **The package disk:** a FAT32 virtio disk with the packages and their signed lists, mounted read-only in the guest; `PKG_PATH` points at it.
- Every test runs as **root**, in the host context, from file systems that allow execution. Each refusal is shown by its outcome: the errno (a Perl `exec` prints it), the kernel's `vexec:` log line, and `refused=` before and after.
- A session boots one throwaway layer several times, so that what boot 1 installs is there at boot 2, without touching the trial's image.

## Test cases
PASS means the outcome is the one expected for this option; the assessment (results file) says what that means for security.

**K1. A curated package installed at run time runs from the next boot.**
Boot 1: record `vexec-status`, `kern.securelevel`. `pkg_add ripgrep` from the package disk; flag every regular file `pkg_info -L` names; copy `ripgrep-15.2.0.vexec` and its signature into `/etc/pukara/packages.d/`; run `rg --version`.
Boot 2 (same layer): `rc.securelevel`'s lines in the console log; `vexec-status`; run `rg --version`.
Expected: boot 1: `EPERM`, `vexec: refused exec of /usr/local/bin/rg … : not listed, sha256 …`, `refused=` +1, `hashes=` unchanged. Boot 2: the package list loaded, `hashes=` grown by the list's distinct hashes, `rg` runs, exit 0.
Pass: all of these.

**K2. A package outside the curated set is refused.**
Boot 1: `pkg_add tree`, flag its files, run `tree` (no list exists to put in place). Boot 2: run it again.
Expected: `EPERM`, "not listed", `refused=` +1 at both boots. Positive control: `rg` runs at boot 2.

**K3. A curated file changed by one byte is refused** (boot 2, once the lists are loaded).
(a) An immutable copy of `rg` with one byte appended; control: an immutable exact copy runs. (b) `jq` (with `oniguruma`, both installed with their lists at boot 1) runs; with `LD_LIBRARY_PATH` pointing at an immutable copy of `libjq.so.2.2` with one byte appended it does not ("refused mmap of ?", "not listed"); with an exact copy it runs.

**K4. The immutability precondition at run time** (boot 2).
At boot 1, `pkg_add lz4` and its list put in place, but its files are not flagged. Boot 2: (a) run `lz4 -V`; (b) open it for writing on descriptor 3, flag it, run it; close descriptor 3, run it again.
Expected: (a) `EPERM`, "not immutable"; (b) `EPERM`, "open for writing", then it runs once closed.

**K5. The root attacker: an unrequested curated interpreter.**
Boot 1: as root at securelevel 2, `pkg_add python-3.14.7p0` and `node`, flag their files, put their signed lists in place, run `python3.14 -c` and `node -e`. Boot 2 (the reboot root can ask for): run them again.
Expected for this option: refused at boot 1 (`EPERM`, "not listed"); both run at boot 2. So the option holds the interpreter back for the rest of the boot, and a reboot, which root can cause, lets it in.
Quantification: as in option 1, from the packing lists.

**K6. Removal and update once flagged** (boot 2).
(a) `pkg_delete ripgrep`. (b) `pkg_add -u -D installed ripgrep`. (c) Positive control: `pkg_add flock` (with its list), never flagged, then `pkg_delete flock`.
Expected: (a) and (b) fail with "Operation not permitted" on the flagged files; record the state left, including the list in `packages.d`. (c) succeeds.
Then what it means for the update path (R4).

**K7. Costs.** (a) to (c) as in option 1: lines of the package lists, the curated set plus the staff-desktop set and the X sets, the 65,536 limit and the 4 MiB table. (d) Load time at boot for a list near the limit: a synthetic package list, signed with the package key, that fills the table to 65,536 with the base list, timed in single-user mode with the commands `rc.securelevel` runs, and in a real boot with `rc.securelevel` instrumented with `time` in the throwaway layer only; and the time to load the 36 real package lists. (e) Signing and release steps (one signature per package, one key more), lines of code, `make-release.py` run time.

**K8. A package list's failure path** (boot 1 prepares, boot 2 shows).
At boot 1, two forged lists are put in `packages.d`: `tree`'s hashes signed with the **release** key (a valid signature by the wrong key), and a copy of `lz4`'s real list with one byte changed and its original signature.
Expected at boot 2: `rc.securelevel` reports both as not verifying and skips them; `tree` is still refused "not listed"; the other package lists load and their programs run; `mode=enforce`. Fails closed.

**K9. Where the hashes come from.** (a) Host: the `@sha` of every file of the curated set equals the SHA-256 of its bytes. (b) Guest: after `pkg_add`, every installed file that a package list names has the listed hash.

**C1. The class question, measured.** (a) In a cell, `tree` (no list at any boot) and a writable, unlisted copy of `rg` run, at boot 1. (b) In the host context, package entries loaded at boot 2 are valid (K1, K5). Expected: both, which shows that on the alpha refinement (a) has no effect.

**G1. The gate.** `boot-test.py` on this option's image. Expected: every step passes, the `vexec` step counting the base list and any package lists.

## Positive controls (summary)
K2: `rg` runs at boot 2. K3: exact immutable copies run. K4: the file runs once closed. K6: a package that was never flagged is removed. K8: other package lists load and their programs run.

## What cannot be tested here, and why
- **A cell-only class**: the kernel has none and checks nothing in a cell (rule 15). Measured (C1) and analysed.
- **Lists inside signed packages**: OpenBSD's packages carry none and re-signing packages (decision AH) is out of scope; the lists travel beside the packages, signed with a key of their own.
- **The list handed over in early boot** by the boot loader: the alpha loads lists from `rc.securelevel`.
- **A newer version of a package**: 8.0 has one version of each; K6 uses a reinstall.
- **Timings on real hardware**: TCG emulation only; the numbers are upper bounds and compared with each other.
- **What a reboot costs running agents**: no agent workload runs in the alpha's cells; the cost is stated from the boot times measured, not observed on agents.
