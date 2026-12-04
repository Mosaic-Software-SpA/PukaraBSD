# R5: a person runs their own code. Comparison of the two options

Results: option 1 in `opt1-dev-cell/results.md` (this branch, trial/r5-dev-cell);
option 2 in `opt2-host-approval/results.md` on branch trial/r5-host-approval.

## Evidence on each side

| Question | Option 1 (dev cell) | Option 2 (host approval) |
|---|---|---|
| Image built and tamper-checked | yes | no: installer stopped (1800 s timeout) |
| Guest sessions | one, setup only (s1) | none |
| Q1-Q5 test cases (C1-C7 / H1-H5) | all NOT RUN | all BLOCKED |
| Defects found | D1: workspace root unreachable (workaround in test script) | none found; nothing ran |

## Verdict

**No verdict on the evidence: neither option has a single test case result.** The
trial does not yet show which option is better.

Provisional preference, by design and not by test: **option 1**. It keeps the host
under securelevel 2 and vexec enforce with no host-side exception, and s1 showed that
part working; option 2 by construction gives approved code the person's full host
reach and needs a reboot per change. Option 1 has to earn this through C2 and C3.

## Next steps

1. Option 1: move the D1 fix into install.site, rebuild, run `s1-s2a.sh` (setup, C1, C2, C7),
   then C3-C6.
2. Option 2: diagnose the installer stop (`pukara-install.console.log` ends at
   `boot> bootimage`), rebuild, run H1-H5.
3. Both: confirm C3.8 (pf rules at securelevel 2) in a guest; it affects either option.
