# Trial r11-refusal-log: results

Only the test plan is committed (5185c99); there is no implementation and
no progress.md. Baseline cases ran in the shared R11 baseline session: `../r11-purpose-release/build/logs/r11-baseline-20261203T105447Z.txt`.

| Test | New design | Baseline |
|---|---|---|
| RL-0, RL-5 | NOT RUN (budget) | not run |
| RL-1 | NOT RUN (budget) | unlisted program refused (EPERM) at securelevel 2 |
| RL-2 | NOT RUN (budget) | root truncates, dd, mv, rm /var/log/messages: all exit 0 |
| RL-3 | NOT RUN (budget) | 300-run burst: refused counter 1 -> 301 |
| RL-4 | NOT RUN (budget) | 6x newsyslog -F: 0 refusal lines left |

## Rubric (static)
- **Security:** the baseline shows root can erase the refusal record; an
  append-only log addresses it.
- **Soundness:** no code to judge; rotation of a sappnd file is the hard part.
- **Fitness:** unknown until implemented.

**Recommendation:** don't adopt yet: implement, then test.
