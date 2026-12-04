# R4 option 1: updates staged while running, applied in early boot — results

Trial `r4-staged`, branch `trial/r4-staged`. Test plan: [test-plan.md](test-plan.md). Test keys only (`pukara-test-release`, and one throwaway key made for test U3a1).

## 1. Verdict

**Not decided: no test ran on an image that carries the fixed tool.** The printf fix (c259cdd) was followed by a release, bundles and an image rebuild at 15:04 on 2026-12-04, but the rebuild was cut off during `make-image.py medium` (the last line of `work/r4/make-image.out` is "medium: checks on the host: 2 s"; only a temporary builder image of 15:05 is left, and `images/pukara.qcow2` is gone, since `make-image.py` removes the old image first). The chained `seq.py` never started: there is no new `seq-*` or `u4-*` directory and no console log after 10:54 on 2026-12-03. Every test of the plan is therefore NOT RUN on the fixed build. The earlier run (below) shows only that refusal by signature and by archive member works; it says nothing yet for or against the design.

## 2. What was built

| Part | File | Lines (code) |
|---|---|---|
| The update tool: stage, verify, status, early-boot apply, boot report; release key built in | `scripts/alpha/site/usr/pukara/sbin/pkr-update` | 662 (541) |
| Bundle builder (host) | `scripts/alpha/make-update.py` | 232 (172) |
| Release: inserts the apply step into OpenBSD's `/etc/rc`, writes the key into the tool, adds `/etc/pukara/applied-release`, `--release-number` | `scripts/alpha/make-release.py` | +66 −1 |
| The apply step in `/etc/rc` (generated, after `mount -uw /`) | `report/rc.diff` of the release | +21 −0 |
| Staging area and test directories made at install | `scripts/alpha/site/install.site` | +7 |
| Boot result logged to syslog | `scripts/alpha/site/etc/rc.securelevel` | +4 |
| Test drivers (not part of a release) | `docs/research/trials/r4-update-path/opt1-staged/driver/` | 840 |

Commits on `trial/r4-staged` (after the test plan, 5d8eb43): 31b7fb1, fb3d755, 32cba1e, af8b805, 5d84bff, b24eadb, 857a94b, c259cdd.

**The design as built** is the one in test-plan section 3, with these changes made during the work:

- **D1, a reboot after a kernel update.** The apply step runs after the loader has loaded the old `/bsd` and `init` has started. A bundle that replaces `/bsd` or `/sbin/init` now ends with exit status 10, and the block in `/etc/rc` reboots at once, before any daemon starts, so that nothing runs on an old kernel with new files. A kernel update therefore takes two boots, each asking for the passphrase at the console (finding 33). Any other non-zero status still stops the boot in single-user mode. The plan's U2 (kernel version shown after "power off, boot") needed this; the plan did not say how the new kernel would come to run.
- **D2, `/etc/pukara/*` flagged at every boot.** The repair step flags every listed file, every file in `/etc/pukara` and the directories `/etc/pukara`, `/usr/pukara`, `/usr/pukara/{bin,libexec,sbin}`. That includes `vexec.mode`, which the alpha left writable: root could set it to `off` and reboot (limit 4). With D2 that route is closed; the boot path routes L1 to L3 stay open.
- **D3, a full build.** The image was built with `make-release.py` and `make-image.py all`, not by single-user edits: the apply step lives in OpenBSD's `/etc/rc`, and the tool must be on the verification list with the release key written into it. Only a full build tests what a release would carry. One consequence seen: `make-image.py all` removes the old image first, so a stopped build leaves none.

## 3. Environment

- Host: QEMU with TCG (no hardware virtualization), guests with 2 processors and 3 GB, under the shared `vmslot` slots.
- Release: `make-release.py` at source commit af8b805, from the alpha's own kernels (`bsd.mp` 5b1a5000…, `bsd` c3e8cd86…), ramdisk and userland: 920 files on the verification list, the tool among them with the release key written in; `report/rc.diff` shows OpenBSD's `/etc/rc` with the 21-line block inserted after `mount -uw /` and nothing removed.
- Image: `make-image.py medium` and `make-image.py install`, log `build/work/r4/make-image.out` in the trial's build directory (all evidence paths below are under `build/trials/r4-staged/build/`). `check-tamper` was not run: it tests the installer's refusal of a tampered medium, which this trial does not change.
- Bundles: `driver/mkbundles.py` with `make-update.py`'s functions, into `work/r4/bundles/` (with `facts.json`). B2 = release 2 on 1 (P-a, P-b, and `/etc/pukara/release`), 102,400 bytes; B3 = release 3 on 2 (P-c: the kernel with `0.0-alpha` changed to `0.0-alphA`, and `/etc/pukara/release`), 33,556,480 bytes; 13 forged or malformed variants.
- A power cut is QEMU stopped by SIGTERM right after the host read the marker line on the serial console: QEMU writes what the guest had already sent to the disk; the guest's memory and anything not yet sent are lost.
- An earlier run of the sequence (`work/r4/invalid-seq-20261203T060709Z-old-image`) ran against the unchanged alpha image, because the image build had failed without the driver noticing (the trial's `upstream/` lacked the signed hash list; `signify` refuses a symbolic link there). It is set aside and counts for nothing.

## 4. Results

Post-fix run (image rebuilt after c259cdd): cut off by a session restart before the image was finished.

| Test | Result | Evidence |
|---|---|---|
| U1 | NOT RUN | no image; no `seq-*` output after 15:04 |
| U2 | NOT RUN | same |
| U3 | NOT RUN | same |
| U4 | NOT RUN (BLOCKED for a volatile write cache, section 6 item 3) | no `u4-*` output after 15:04 |
| U5 | NOT RUN | same |
| U7 | NOT RUN | same |
| L1 | NOT RUN | same |
| L2 | NOT RUN | same |
| L3 | NOT RUN | same |

For the record, the previous run before the fix (`work/r4/seq-20261203T105148Z/seq.log`, image of 2026-12-03 10:51) is superseded and counts only as a lead: 20 checks, 9 failed. T1 (6 checks) and U3a (3 checks) and U3d d1a, d1b passed. Every other U3d check (d2a, d2b, d2c, d4, d5, d6a, d6b, d11, d12) failed because the tool printed `printf: not found` and refused every bundle as "the header's signature does not verify", whatever the real fault; the same error refused the genuine B2 in `u4-20261203T105359Z/u4.log` (0 checks). That run stopped after U3; U1, U2, U5, U7 and L1 to L3 were never reached. This is the bug c259cdd fixes.

## 5. Costs (U6)

NOT RUN. The U6 timing runs live in `driver/u4.py`, which has not run on the fixed build. Measured so far only as baselines: T0 on the alpha image, power-on to login 40.8 s and 40.3 s; with the tool installed (pre-fix image, nothing staged), the apply step reported "nothing staged; release 1 (2 s)" and boot ended at 42.1 s (`logs/session-20261203T105359Z-r4-u4-base2-b1.console.log`). No figure for applying a bundle exists yet.

## 6. What the design leaves open

1. **The boot path before the apply step** (L1, L2): `/etc/rc` (which holds the apply step), `rc.securelevel`, `rc.conf.local`, `fstab`, the key file `rc.securelevel` reads, and `/` itself are not flagged. Root at securelevel 2 can change them and have code run at the next boot at securelevel 0. The update path is only as strong as that path, which is not R4's to fix.
2. **The kernel** (L3, finding 12): `/bsd` carries no flag, `/bsd.upgrade` can be created, `/etc/boot.conf` is writable, and the loader does not verify the kernel. A signed kernel update is worth only as much as that.
3. **A disk with a volatile write cache**: BLOCKED here (section 4, U4).
4. **The floor** (`/etc/pukara/applied-release`) is a flagged file in a flagged directory: it holds against root at securelevel 2, not against someone who boots single-user with the passphrase (finding 3's TPM floor is not available).
5. **One key** signs lists, bundles and set manifests; what keeps them apart is the parsers (the bundle's first two lines are `format pukara-update 1` and `purpose system-update`; U3d d4 and d5). A release design should sign with a context prefix or with separate keys.
6. **Releases form a chain** (`base` must be the applied release): a machine that missed releases needs each bundle in turn, or the builder must make a bundle per (base, release) pair.
7. **Every boot asks for the passphrase** (finding 33): no unattended update, and a kernel update asks twice.
8. **`init` and the `/etc/rc` shell** run the code they were started with until the next boot (a rename keeps the old file open); only a new `/bsd` or `/sbin/init` makes the apply step reboot.
9. The tool runs as `sh pkr-update`, so its own integrity rests on its flag and its flagged directories, not on load-time verification (which is not on yet in early boot anyway).

## 7. Assessment by the rubric

Not assessed: no rubric criterion can be scored without U1 to U7 on the fixed build. Next step: rebuild the image (`make-image.py medium` and `install`), then run `driver/seq.py` and `driver/u4.py`, and fill sections 1, 4, 5 and 7 again.
