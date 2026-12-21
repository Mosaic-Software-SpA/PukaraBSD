# R5, option 1: a development cell for each person. Results

Status: **mostly run** (run r5c3). C1, C2 (except C2.5/C2.6), C3.3-C3.7, C4, C6, C7 pass;
C5.4 and C5.7 fail; C3.1/C3.2 blocked by the test setup. Evidence logs are in the trial's
git-ignored `build/trials/r5-dev-cell/build/logs/`.

## What ran

| Step | Result | Evidence |
|---|---|---|
| Release and image build (implementation 7f62fcf) | PASS | `r5-make-image-all.out`: medium, installer (159 s), first boot (53 s), secrets search |
| Tamper check of the medium | PASS | `r5-make-image-all.out`: one changed byte of site80.tgz; installer reported the checksum failure, exited 1, installed nothing |
| s1 setup session | PARTIAL | `r5o1-s1.out`, `session-r5o1-s1-20261203T104633Z.out` |

What s1 showed (from `r5o1-s1.out`):

- Host state as designed: `kern.securelevel=2`, vexec `mode=enforce hashes=799 refused=0`;
  `/workspace` mounted `nodev,nosuid` with user quotas; `/home`, `/tmp`, `/var` `noexec`.
- `pukara-devcell` created cells for alice (user 30001, cell 50001, routing domain 11,
  pair0/pair1 10.77.1.0/30) and bob (30002, 50002, domain 12); the default route in domain 11
  points at the host end of the pair; pf rules for the `devcell` group loaded.
- An agent cell (agent1, loopback-only routing domain 101) was created beside them.
- **Defect D1**: `/workspace` stayed `build:wobj 770` (install.site set the mode on the
  mount point, not on the mounted root). Every later step failed:
  `pukara-kctl: chdir /workspace/alice: Permission denied`, the same for bob. So alice's
  tools (comp80, packages) were never unpacked. Workaround committed in s1-setup.sh (929d721);
  not yet run.
- Observed, not yet judged: `lo11` has no `UP` flag; `/etc/resolv.conf` is missing
  (C3.1 needs a resolver); doas grants alice and bob `nopass` root for `pukara-devcell`
  (its argument handling becomes part of the attack surface; review before C2).

## Test cases

Run r5c3 (2026-12-06, image rebuilt by chain2 from 55428ca; sessions from `notes/chain3.sh`).
Logs in the trial's `build/logs/`: `r5c3-s1s2a.out`, `r5c3-s2b.out`, `r5c3-s3a.out`, `r5c3-s3b.out`.
Run r5c2 built the release and image (PASS, `r5c2-release.out`, `r5c2-image.out`), but its sessions are void:
`s1-s2a.sh` looked for its sub-scripts beside itself, and only it reaches the guest. Fixed: it now runs them
from `$PKR_IN`, where they are copied (test-harness fault, not the option).

| Test | Result | Evidence |
|---|---|---|
| C1 own program in the cell, refused on the host | PASS | `r5c3-s1s2a.out:145-152`: hello-v1 and r5probe (unlisted) run in cell 50001; host root refused, exit 126, EPERM, kernel log line, counter 0 to 2; control `/bin/echo` copy runs |
| C2.1-C2.4, C2.7 (process view) | PASS, except `ps` (not shown) | `r5c3-s1s2a.out:161-189`: ESRCH for kill, ptrace, getpgid, getsid, getpriority, EVFILT_PROC, proc_args; same answer for a missing PID; controls succeed. The `ps` control (line 190) failed, a test-script fault, so that `ps` in the cell lists only the cell's processes (line 189) is not shown |
| C2.5 ktrace, C2.6 F_SETOWN | BLOCKED | `r5c3-s1s2a.out:174-179`: the cell got ESRCH (stronger than the expected EPERM), but the controls also got ESRCH: the target process had already exited, so the test proves nothing |
| C2.8 files | PASS | `r5c3-s1s2a.out:191-202`: EACCES on 7 paths; each owner reads its own |
| C2.10-C2.14 cell entry, kernel controls, root, broker, uid 0 | PASS | `r5c3-s1s2a.out:205-245` (set-user-ID copy runs as 30001; broker socket EACCES; uid 0 cell-exec refused); controls succeed |
| C3.1, C3.2 resolve and connect outside | BLOCKED | `r5c3-s2b.out:16-31`: the fake outside (resolver, web) did not answer even host root (line 16, 27): a test-setup fault. UDP send from the cell worked (line 30) |
| C3.3-C3.7 inbound closed, host, other cells, rtable, agent cell | PASS (judged) | `r5c3-s2b.out:32-54`; the cell's own loopback answered ETIMEDOUT, not the ECONNREFUSED the script expected, so the script printed FAIL for C3.4 (line 37); graded PASS because no connection was made |
| C3.8 `pfctl` from the cell | PASS (cell side) | `r5c3-s2b.out:55`: `/dev/pf: Permission denied`. Host root at securelevel 2 still not tested |
| C4 nothing unverified runs on the host after a reboot | PASS | `r5c3-s3a.out:95-110` (89 writes refused, crontab/at refused, schg and mknod refused); `r5c3-s3b.out:6-44` (no refusal or workspace exec at boot, 76 host files unchanged, no marker, planted files refused to root, cell works after reboot). The FAIL at `r5c3-s3b.out:5` is the script expecting 920 hashes; the kernel holds 799 (see note) |
| C5.1, C5.5 measures | measured | `r5c3-s2b.out:70-74`: 0.13 s to enter; lines 99-101: 200 x true 2.01 s host, 2.01 s cell |
| C5.2 compile loop, C5.3 package tools | PASS | `r5c3-s2b.out:94-98` |
| C5.4 long-running service, 10 minutes | FAIL | `r5c3-s2b.out:118-124`: good_rounds=0, server gone; the script printed `ok` wrongly (its check matches any `good_rounds=`) |
| C5.6 process cap | PASS | `r5c3-s2b.out:103-104`: 252 of 300 started, EAGAIN, cell usable after |
| C5.7 quota | FAIL | `r5c3-s2b.out:105`: bob wrote 30 MB, no EDQUOT |
| C6 interactive cell | PASS | `r5c3-s2b.out:143-145` |
| C7 fails closed | PASS | `r5c3-s1s2a.out:247-254` |

Note: the release's site list has 920 entries, but every session shows `hashes=799` loaded. Since explained: the list has 920 files with 799 distinct contents, and the kernel keeps each distinct hash once ([comparison](../comparison.md)).

## Rubric assessment

- **Security**: the boundary holds in every case run: own code runs only in the cell (C1), the cell
  cannot see or reach host processes, files, kernel controls, the broker or root (C2), inbound and
  cross-cell traffic is closed and the routing domain is fixed (C3.3-C3.7), and nothing planted runs on
  the host after a reboot (C4). Open: outbound (C3.1-C3.2) blocked by the test setup; C2.5/C2.6 inconclusive;
  the `nopass` doas rule; pf rule changes by host root at securelevel 2.
- **Soundness**: D1 fixed in install.site (55428ca); no new defect in the option itself. Two test-script
  faults found (C5.4 false `ok`, C2.7 `ps` control).
- **Fitness**: good for builds and tools (C5.2, C5.3, C6; entry 0.13 s, no exec cost). Two failures:
  a long-running service did not survive (C5.4), and the per-person quota is not enforced (C5.7).
