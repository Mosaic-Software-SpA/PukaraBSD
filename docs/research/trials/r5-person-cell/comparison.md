# R5 (a person's own code): comparison of the two options

Written by the orchestrator after the settling runs of 6 December 2026. The evidence is in each option's
`results.md`; every result used here was checked against the raw guest output that the results file names.

| | Opt. 1: a development cell for each person | Opt. 2: on the host, after an approval |
|---|---|---|
| The person's own code runs | PASS: a freshly built program runs in the cell (C5.2). The same file is refused on the host, for root too (C1) | PASS after an approval and a reboot (H1); a second approval works (H3); unapproved code is refused |
| What that code can reach | The cell only. The person's host processes are invisible and their host home is unreadable (C2); another person's cell cannot be reached (C3.5); 89 write attempts to the host were refused, and nothing planted ran after a reboot (C4) | The person's processes, key and files on the host (H2). The same program in a cell got "permission denied" |
| Does the mechanism admit only what was meant | Nothing is admitted to the host | **FAIL (H4):** an approved runner ran a payload from the person's no-exec home, and an approved interpreter ran unapproved scripts |
| Can root turn the mechanism to its own use | Entering a cell as uid 0 is refused by the kernel (C2.14) | **FAIL (H5):** root swapped the approval key and approved its own program, which ran after the reboot. An older signed list still verifies, so root can roll back |
| Cost | Entering the cell takes 0.13 s; programs run at host speed | A reboot for each approval |
| Failures that are not about the boundary | A long-running service in the cell died (C5.4); a 20 MB quota was not enforced (C5.7) | none recorded |
| Not shown | C3.1 and C3.2 (the test's stand-in for the outside network answered nobody); C2.5 and C2.6 (the target had exited) | H4 and H5 were the last tests |

Both trials' scripts print a failed hash count (they expect 920). That is a fault in the scripts: the release lists
920 files with 799 distinct contents, and the kernel stores each distinct hash once.

## Verdict

**Option 1, the development cell.**

- **Security.** Option 1 keeps the host under securelevel 2 and vexec with no exception, and every boundary test
  that ran held. Option 2 puts the person's code on the host, where it reaches their key and files, and its
  approval can be widened (H4) and taken over by root (H5).
- **Soundness.** Option 1 does what it says in every boundary test. Option 2 works for single programs only.
- **Fitness.** Option 1 costs 0.13 s to enter and no reboot. Its two failures (the service, the quota) need fixing
  before staff use it, and neither weakens the boundary.

## Still open

Option 1: the service that died (C5.4), the quota (C5.7), and the four blocked checks.
