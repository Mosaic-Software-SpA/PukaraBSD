# R5, option 2 (unlisted code on the host after an approval): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 1 | By design an approved interpreter runs anything (H4), and root swapped the key and approved itself (H5) |
| Ease of implementation | 4 | 151 image lines, userland only, one fix before it worked |
| Ease of maintenance | 2 | An approval key to guard, and a signed approval plus a reboot for each change of each person |

## How secure the method is
- Held: the approved hash runs, unapproved binaries and shared objects refused (H1; session-r5o2-c-...out:6, :8).
- By design: approved code has the person's full host reach, her processes, key and files (H2).
- Got through, by design: approved `r5runner` ran a payload from a noexec home; `lua54` runs any script (H4, :47).
- Got through: root at securelevel 2 replaced key, list and signature; its own program ran next boot (H5).
- Got through: an older signed list still verifies, so rollback works (H5, session-r5o2-e-...out:7).
- Reason for 1: the method puts unlisted code on the host and lets one approval cover an interpreter.
- Comparison: docs/research/trials/r5-person-cell/comparison.md, line 9 and 11.

## How easy it was to implement
- Size: openbsd-patch +0 -0, image +151 -2, tools +0, build +7, docs +367; 6 commits.
- Fault: a request did not build on the pending request. Option's own; fixed in 0bb6e09.
- Fault: the first installer build stalled in the loader for 1800 s. Not the option's; rebuilt, passed.
- Fault: scripts expected 920 hashes; the kernel holds 799 distinct ones. Test's.
- Still not working: nothing in the mechanism; the security faults are the method's.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: 151 lines.
- Work for each person: each change needs a signed approval and a reboot (H3).
- Keys or secrets added: an approval key; root can replace it today (H5).
- Work for each release: the approved lists must be carried and re-checked against the new base list.
- Breaks without notice: rc ordering of list loading; H1 and H3 scripts would catch it.
- Automated test: yes, sessions A, I1, C, I2, E, F (notes/runs/all.log), not in the release build.
