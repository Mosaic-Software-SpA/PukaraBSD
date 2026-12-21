# R5, option 1 (a development cell for each person): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 4 | Every decisive attack run was refused; outbound, ktrace/F_SETOWN and pf at securelevel 2 not shown |
| Ease of implementation | 3 | 282 image lines, no OpenBSD patch, but several rounds of fixes; C5.4 and C5.7 fail |
| Ease of maintenance | 2 | Own files only, but a cell to create for each person and a nopass doas rule to keep reviewed |

## How secure the method is
- Own code runs in the cell and is refused on the host, with a control (results.md, C1; r5c3-s1s2a.out:145-152).
- The cell cannot see host processes, files, kernel controls, the broker or uid 0 (C2, C2.8, C2.10-C2.14).
- Inbound, other cells, routing domain and agent cell closed (C3.3-C3.7; r5c3-s2b.out:32-54).
- Nothing planted runs on the host after a reboot; 89 writes refused (C4; r5c3-s3a.out, r5c3-s3b.out).
- Not shown: outbound C3.1/C3.2 (test setup fault), C2.5/C2.6 (inconclusive), pfctl by host root at securelevel 2.
- Open: doas grants each person nopass root for `pukara-devcell`; its argument handling is attack surface.
- Comparison: docs/research/trials/r5-person-cell/comparison.md, line 9 and 11.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +282 -0, tools +0, build +1, docs +1636; 7 commits.
- Fault D1: `/workspace` mode set on the mount point, not the mounted root; cells could not enter it. Option's own; fixed in 55428ca.
- Fault: symlinked SHA256.sig refused by signify, image build failed. Test harness's; fixed by copying.
- Fault: run r5c2 sessions void, script looked for sub-scripts beside itself. Test's; fixed.
- Fault: scripts expected 920 hashes; the kernel holds 799 distinct ones. Test's.
- Fault: C5.4 check printed `ok` wrongly; C2.7 `ps` control failed. Test's.
- Still not working: long-running service in a cell (C5.4), per-person quota not enforced (C5.7).

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: 282 lines (pukara-devcell, install.site, pf rules).
- Work for each person: create a cell (user, routing domain, pair interfaces, quota). Each person also adds a nopass doas line.
- Work for each release: none beyond the normal image build.
- Keys or secrets added: none.
- Breaks without notice: rdomain, pair and quota behaviour; the session scripts would catch it.
- Automated test: yes, the r5c3 session scripts (notes/chain3.sh), not part of the release build.
