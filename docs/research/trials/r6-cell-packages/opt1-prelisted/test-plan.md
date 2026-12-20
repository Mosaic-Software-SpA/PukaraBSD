# R6, option 1: the curated set pre-listed in the release ("plan 21's refinement (b)")

Test plan, written before the implementation. Trial `r6-prelisted`, branch `trial/r6-prelisted`, made from the alpha commit `d48e75f`. The same test IDs are used for option 2 (`opt2-next-boot`, branch `trial/r6-next-boot`), so that the two can be compared test by test.

## The option, in the audit's words
Third audit, section 5:

> **R6. Cell packages without a reboot** (BS).
> 1. **Plan 21's refinement (b) (recommended).** The release manifest lists every file of the curated set, installed or not. For: adding a tool needs no reboot. Against: what may run is everything signed for the release, and the manifest grows.

Section 3, item 10: "*Recommended:* plan 21's refinement (b). The release manifest lists every file of the curated set, installed or not, so installing needs no reboot. Keep the next-boot rule for code that runs on the host."

Plan 21, refinement (b): "The release's signed manifest lists every file of the whole curated set (decision AH), installed or not. Installing then needs no reboot and still adds nothing to the kernel's list on a running system. Against: what may run is everything signed for the release and not what this machine installed, and the manifest grows."

## What it must achieve
1. A curated package that is not installed can be installed on a running system at securelevel 2, under `enforce`, and its programs then run without a reboot.
2. The kernel's table never changes on the running system: nothing is added after the mode is raised (rule 4).
3. Nothing outside the curated set runs, and nothing of it runs if it was changed, can still change, or is open for writing.
4. A failure fails closed: if the curated list does not verify, its files are refused and the base list is still enforced.

## An important fact, and how this trial deals with it
The alpha's list is hash-only, with no class (host or cell-only), and in a cell nothing is checked (rule 15 of `load-time-verification-list.md`). So on the alpha:
- a package runs in a cell without any list entry at all, under either option, and decision BS's "valid only in cells" has no effect yet;
- an entry of the curated list is valid in the host context too, so this option cannot "keep the next-boot rule for code that runs on the host" (item 10) without a class.

This trial therefore tests **the mechanism** where vexec does check, in the host context: pre-listed hashes, a run-time `pkg_add`, `chflags schg` at securelevel 2, and the files passing vexec without a reboot. The class question is treated apart (test C1, and an analysis in the results): it is measured, and what a cell-only class would add is analysed. No kernel change is prototyped (reasons in the results: the class is the same question for both options, it needs checked cells, whose design is not specified, and the one kernel-build slot of the host is shared by every trial).

## Implementation under test (planned)
- `scripts/alpha/pkglist.py` (new): reads a verified OpenBSD package as data, without extracting or running anything: its packing list (`+CONTENTS`, with `@sha` per file in base64) and its members. Each file's `@sha` must equal the SHA-256 of its bytes in the archive. A file is listed by the alpha's own rule (`runs_as_code` in `make-release.py`): an execute bit, or an ELF program or shared object.
- `scripts/alpha/make-release.py --curated DIR`: writes `/etc/pukara/vexec.curated` and its signature (release test key) into the site set: every file of the curated set that can run as code, installed or not. The package files must equal their lines in `upstream/SHA256.lock`; the distinct hashes of both lists together must fit the kernel's 65,536.
- `scripts/alpha/site/etc/rc.securelevel`: after the base list, verify and load `vexec.curated`, then raise the mode. A curated list that does not verify, or that the kernel refuses, is reported and leaves the base list enforced.
- `scripts/alpha/boot-test.py`, step `vexec`: the kernel's count is compared with the distinct hashes of both lists.
- `upstream/SHA256.lock`: the curated packages' hashes. `scripts/alpha/fetch-packages.py` also takes an exact file name (8.0 has two Pythons): shared with option 2.

## Environment
- The alpha image rebuilt from this branch: `make-release.py --curated` with the alpha's own kernel (`bsd.mp` `5b1a5000…`, unchanged), base kernel, ramdisk and userland, then `make-image.py all`. OpenBSD 8.0 amd64, Secure Boot with test keys, encrypted root, securelevel 2, vexec `enforce`; `/usr/local` mounted `wxallowed`; `/tmp`, `/var`, `/home` `noexec`.
- QEMU under TCG (no hardware virtualization), guests under `vmslot`, 2 processors, 3G.
- **The curated set** (audit section 6.2, agent host): `codex crush git ripgrep jq python-3.14.7p0 go rust node` and their dependencies, 36 packages, 573 MB, fetched by `fetch-packages.py`, each checked against 8.0's signed package list.
- **A package outside the set:** `tree-0.62`, fetched the same way, not in the curated list.
- **The package disk:** a FAT32 virtio disk holding the packages, mounted read-only in the guest; `PKG_PATH` points at it. `pkg_add` checks OpenBSD's signature on each package as usual.
- Every test runs as **root**, in the host context, from file systems that allow execution (`/usr/local`, `/usr/pukara/test-work`), never from a `noexec` one.
- Each refusal is shown by its outcome: the errno (a Perl `exec` prints it), the kernel's `vexec:` log line, and `refused=` of `pukara-kctl vexec-status` before and after.
- Guest scripts and the driver: `docs/research/trials/r6-cell-packages/tests/` on this branch. A session can boot one throwaway layer several times, so that a state can be carried into the next boot without touching the trial's image.

## Test cases
PASS means the outcome is the one expected for this option; the assessment (results file) says what that means for security. Every case gives the evidence named.

**K1. A curated package installed at run time runs without a reboot.**
Steps: boot (multi-user, securelevel 2, enforce). Record `vexec-status`, `sysctl kern.securelevel`. `pkg_add ripgrep` from the package disk; `chflags schg` on every regular file `pkg_info -L` names; run `rg --version`. Record `vexec-status` again.
Expected: `rg` runs, exit 0, at securelevel 2; `hashes=` unchanged (the table took nothing); `refused=` unchanged by the run; no `vexec:` line names `rg`.
Pass: all of these. Fail: a refusal, or a change of `hashes=`.

**K2. A package outside the curated set is refused.**
Steps: `pkg_add tree` (OpenBSD-signed, so `pkg_add` accepts it); flag its files; run `tree`.
Expected: `EPERM` (errno 1); a line `vexec: refused exec of /usr/local/bin/tree by … : not listed, sha256 …`; `refused=` +1. Positive control: K1's `rg` runs in the same boot.
Pass: all three, and the control.

**K3. A curated file changed by one byte is refused.**
(a) A program: an immutable copy of the installed `rg` with one byte appended, run from an executable file system. Positive control: an immutable exact copy at the same place runs.
(b) A shared library: `pkg_add jq` (with `oniguruma`), flagged; `jq` runs (control). Then `jq` with `LD_LIBRARY_PATH` pointing at an immutable copy of `libjq.so.2.2` with one byte appended, and, as control, at an immutable exact copy.
Expected: (a) `EPERM`, "not listed", count +1; the exact copy runs. (b) the changed library is refused when `ld.so` maps it ("refused mmap of ?", "not listed"), `jq` does not run; with the exact copy `jq` runs.

**K4. The immutability precondition at run time.**
(a) `pkg_add lz4`, not flagged; run `lz4 -V`. (b) Open `/usr/local/bin/lz4` for writing on descriptor 3, then `chflags schg` it, run it; close descriptor 3, run it again.
Expected: (a) `EPERM`, "not immutable"; (b) `EPERM`, "open for writing", then it runs once closed (positive control).

**K5. The root attacker: an unrequested curated interpreter.**
Steps: as root at securelevel 2, `pkg_add python-3.14.7p0` and `node`, flag their files, run `python3.14 -c` (with `ctypes` calling into libc) and `node -e`.
Expected for this option: both run, by design, in the host context, without a reboot. Record which other program would equally be available.
Quantification (host-side, from the packing lists): how many files of the curated set may then run, how many are programs, and how many are interpreters, compilers, network clients, set-ID, or `WXNEEDED` (their run-time code is outside load-time verification).
Pass: the expected outcome is observed and the numbers are given. (It is not a security pass: the results assess it.)

**K6. Removal and update once flagged.**
(a) `pkg_delete ripgrep` after K1 (its files are immutable). (b) `pkg_add -u -D installed ripgrep` (reinstall with the same version: 8.0 has no newer one). (c) Positive control: `pkg_add flock` (a small curated package), never flagged, then `pkg_delete flock`.
Expected: (a) and (b) fail with "Operation not permitted" on the flagged files; record the state `pkg_delete` and `pkg_add` leave (package database, files). (c) succeeds.
Then what it means for the update path (R4): a new version has new hashes, which no running table holds.

**K7. Costs.**
(a) Lines of the curated list (listed files and distinct hashes), all files of the set (what a manifest of every file would carry), per package.
(b) The same for the curated set plus the staff-desktop set of section 6.2 (labwc, foot, fuzzel, swaylock, Firefox ESR, zathura with mupdf, KeePassXC, wireguard-tools, with dependencies, from their packing lists) and the X sets those need.
(c) The 65,536-hash limit and the fixed 4 MiB table: the headroom left; and in single-user mode, a list of 65,537 lines is refused by `pukara-kctl`, and a list that takes the table past 65,536 distinct hashes is refused by the kernel (`ENOSPC`), its earlier batches staying.
(d) Load time at boot for a list near the limit: a signed synthetic list that fills the table to 65,536 with the base list, timed (1) in single-user mode with the commands `rc.securelevel` runs, and (2) in a real boot with `rc.securelevel` instrumented with `time` in the throwaway layer only. Also the base list and the real curated list.
(e) Signing and release steps per release; lines of code; `make-release.py` run time with and without `--curated`.

**K8. The curated list's failure path.** In a throwaway layer, single-user: one byte of `vexec.curated` changed. Boot multi-user.
Expected: `rc.securelevel` says the curated list does not verify; `vexec-status` shows `mode=enforce` with the base list's hashes only; a base program runs (control); an installed, flagged curated program is refused "not listed". Fails closed.

**K9. Where the hashes come from.** (a) Host: for every file of the curated set, the `@sha` of the packing list equals the SHA-256 of its bytes in the archive (counts; any mismatch fails). (b) Guest: after `pkg_add`, every installed file that the curated list names has the listed hash (`sha256 -q`), so `pkg_add` installs the bytes the list was made from.

**C1. The class question, measured.** (a) In a cell (`pukara-kctl cell-exec`), `tree` (not listed) and a writable, unlisted copy of `rg` run. (b) In the host context, curated entries are valid (K1, K5). Expected: both, which shows that on the alpha a cell-only class has no effect and that the curated list widens the host.

**G1. The gate.** `boot-test.py` on this option's image. Expected: every step passes, the `vexec` step counting both lists.

## Positive controls (summary)
K2: `rg` runs in the same boot. K3: exact immutable copies run. K4: the file runs once closed. K6: a package that was never flagged is removed. K8: a base program runs. Each refusal is matched by the same command succeeding where the rule under test does not apply.

## What cannot be tested here, and why
- **A cell-only class**: the kernel has none and checks nothing in a cell (rule 15). Measured (C1) and analysed, not tested.
- **The list handed over in early boot** by the boot loader: the alpha loads lists from `rc.securelevel`; both options are tried on that path.
- **A newer version of a package**: 8.0 has one version of each; K6 uses a reinstall.
- **Timings on real hardware**: TCG emulation only; the numbers are upper bounds and compared with each other, not taken as absolute.
- **A person's approval of an install**: no approval path exists in the alpha.
