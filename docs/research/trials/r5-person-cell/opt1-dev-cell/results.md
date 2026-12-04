# R5, option 1: a development cell for each person. Results

Status: **incomplete**. The image was built and checked; one guest session
(s1, setup only) ran. No test case C1-C7 has run. Evidence logs are in the
trial's git-ignored `build/trials/r5-dev-cell/build/logs/`.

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

| Test | Result | Evidence |
|---|---|---|
| C1 own program in the cell, refused on the host | NOT RUN | blocked by D1; script s2a ready, not run |
| C2.1-C2.14 isolation from host, other cells, privileged operations | NOT RUN | as C1 |
| C3.1-C3.7 network | NOT RUN | cell plumbing exists (s1), no traffic tested |
| C3.8 `pfctl -f` at securelevel 2 | NOT RUN | source reading only (progress notes): `pfioctl()` has no securelevel test; not confirmed in a guest |
| C4 nothing unverified on the host after a reboot | NOT RUN | |
| C5 daily-work measurements | NOT RUN | no MEASURE line: the unpack step failed |
| C6 interactive cell | NOT RUN | |
| C7 fails closed | NOT RUN | |

## Rubric assessment

- **Security**: not established. The design holds the host side (securelevel 2, vexec
  enforce, `nosuid` workspace), shown in s1, but no boundary test (C2, C3) has run.
  Open risks found so far: the `nopass` doas rule, and the pf-at-securelevel-2 claim
  (C3.8), which affects every option.
- **Soundness**: one real defect (D1) found by the first session; the workaround is in a
  test script, not in install.site. The fix belongs in install.site before results count.
- **Fitness**: unknown; no measurements (C5) exist.
