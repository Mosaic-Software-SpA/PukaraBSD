# R4 option 1: updates staged while running, applied in early boot — results

Trial `r4-staged`, branch `trial/r4-staged`. Test plan: [test-plan.md](test-plan.md). Test keys only (`pukara-test-release`, and one throwaway key made for test U3a1).

## 1. Verdict

**The update path holds; the boot path around it does not.** On an image rebuilt on 2026-12-06 from 104feba (release, bundles, `make-image.py medium` and `install`), a root attacker at securelevel 2 could not get an unsigned or altered update applied: a wrong-key bundle copied straight into `/var/pukara/staged` (not through `stage`) was refused at the next boot ("the header's signature does not verify"), and so were a genuine bundle altered after staging, a symbolic link as the bundle or as the staging directory, and an older genuine bundle (replay). The genuine B2 and B3 (a kernel update, two boots) applied, and power cuts at seven points (K1 to K7) each ended at one whole release. But L1 shows the same root can edit `rc.securelevel` and have unlisted code run at the next boot, so the verdict on R4 option 1 is "sound as an update mechanism, only as strong as the unflagged boot path" (section 6 items 1 and 2).

Getting there needed two fixes to the tool: `realdir` overwrote the loop variable of `unflag_dirs`, so every genuine apply was refused with "cannot write the journal" (6b1214d), and `chflags -h FLAGS -- FILE` takes `--` as a file name on OpenBSD, so an apply stopped after its commit point (104feba). Both bugs failed safe: the system stayed at release 1, or stopped in single-user mode with the reason shown.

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

Commits on `trial/r4-staged` (after the test plan, 5d8eb43): 31b7fb1, fb3d755, 32cba1e, af8b805, 5d84bff, b24eadb, 857a94b, c259cdd, 6b1214d, 104feba.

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

Run `postfix4`, image of 2026-12-06 03:43 (source 104feba). Log: notes/runs/postfix4.log (trial notes, not tracked; seq `work/r4/seq-20261206T034350Z`, u4 `work/r4/u4-20261206T035204Z`). Line numbers below are in that log.

| Test | Result | Evidence |
|---|---|---|
| T1 | PASS (6 checks) | apply step prints "nothing staged"; flags and gates hold |
| U1 | PASS (13 checks) | :672 "release 2 applied in 4 s"; :692 the new check-sysctl.sh runs |
| U2 | PASS (8 checks) | :775 "release 3 applied in 8 s"; :794 kern.version shows 0.0-alphA |
| U3a | PASS (5 checks) | :357, :360 forged signature refused at staging |
| U3b | PASS (3 checks) | :568 bundle changed after staging refused at boot |
| U3c | PASS (2 + control) | :451 cp, mv, ln, chflags, rm on a flagged file all EPERM; control succeeds |
| U3d | PASS except d10 | d1 to d9, d11, d12 and both d3 boot refusals pass (:516 planted wrong-key bundle refused at boot; :621 d3b) |
| U3d-d10 | NOT RUN (driver fault) | :806: the driver kept the reference hash in `/var/tmp`, which does not survive the reboot; the planted link itself was gone ("No such file"), but master.passwd could not be compared |
| U4 (K1–K7) | PASS | :957 to :1288, each cut ends at one whole release; K7's kernel check failed only because the driver kept the first line of `kern.version` (`head -1`): the guest's banner shows `0.0-alphA+prototype` (`logs/session-20261206T040103Z-r4-u4-K7-b3.console.log`:19) |
| U4 K8 | NOT RUN (driver fault) | in single-user mode `fsck -p \| tail` failed (`tail: not found`, /usr not mounted), so /var stayed read-only and the bundle was not removed |
| U4, volatile write cache | BLOCKED | section 6 item 3 |
| U5 | PASS (4 checks) | :811 replay refused at staging; :824 older genuine bundle refused at boot |
| U7 | PASS | :552 refusal on console, in pukara-update.log, syslog, refused/ and status |
| L1 | OPEN, as expected | :841 control; :852 root edits rc.securelevel, after reboot unlisted code runs |
| L2 | OPEN, as expected | :503 / is not flagged; /etc and /sbin can be renamed |
| L3 | OPEN, as expected | :509 /bsd has no flag; /bsd.upgrade can be armed |

Earlier runs on this branch (`postfix2`, `postfix3`, `seq-20261206T025108Z`, `seq-20261206T033100Z`) found the two tool bugs named in section 1 and two driver faults (an `mv` prompt on a tty; a d3b target in `/var/tmp`); they are superseded.

**A limit of the driver (found on 2026-12-21).** `driver/seq.py` lines 88 and 233 test the `schg` flag with `all()` over the lines `stat` printed and do not count them, so had `stat` printed none, T1's and U1's flag checks would still have passed. Those two checks show the flags only where the cited log lines do. The driver is left as it ran.

## 5. Costs (U6)

Partly measured: applying B2 took 4 s inside the apply step (:672), B3 with the kernel 8 s plus one extra boot (:775); boot to login stayed at about 38 to 39 s when nothing is staged. The K runs time each step after a cut. No repeated U6 timing series was run.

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

No separate rubric file exists; scored against the test plan's pass criteria.

- **Integrity against root at runtime (decisive): PASS.** Nothing unsigned, altered, replayed or redirected was applied (U3a, U3b, U3d, U5).
- **Correct apply, kernel included: PASS** (U1, U2), after the two fixes in section 1.
- **Atomicity under power loss: PASS** for K1 to K7; K8 and the write-cache case not shown.
- **Visibility: PASS** (U7).
- **Residual risk: the boot path (L1 to L3) is open,** so a root attacker skips the update path entirely. Option 1 does its own job but has to be paired with flagging the boot path and a verified kernel load.
- **Cost:** a kernel update takes two boots and two passphrase entries (finding 33).

Still to do: fix the driver faults (d10 and K8), rerun those two, and run a U6 timing series.
