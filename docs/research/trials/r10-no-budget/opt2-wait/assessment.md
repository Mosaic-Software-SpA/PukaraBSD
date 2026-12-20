# R10, option 2 (wait until tokens can be bought): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | Refusals held in a run with a positive control; staff machines meanwhile keep no invariant |
| Ease of implementation | 5 | By analysis: no code; one test-script fault only |
| Ease of maintenance | 4 | By analysis: nothing to carry now; the open decisions must be revisited, with no date |

Adjusted in review: security 4 to 3. Rule N5: nothing fails open, but only because no machine may be used; the staff's machines keep none of the invariants meanwhile. See `docs/research/option-ratings.md`, "How the ratings were made comparable".

## How secure the method is
- W0: securelevel 2, vexec enforcing (results.md, line 12).
- W1: with no signer the broker does not start, so nothing can be approved (results.md line 13).
- W1c, the positive control: the same software key, once enrolled, works end to end (line 14).
- W2: only test release keys are present, the release is marked not for use (line 15).
- Not 5: no attack as root was run, and the staff's own machines keep none of the invariants for an unfixed time (W3, line 47).

## How easy it was to implement
- Size: openbsd-patch 0, image 0, tools 0, build 0; docs +220 (plan, session script, results).
- Rated 5 because nothing ships: no code, and the plans already say it.
- Fault: the session script's function `stop()` clashed with ksh's alias `stop`. The test's; renamed (`333a7f9`).
- Fault: W1's plan expected the refusal at approval, not at start. The plan's.

## How easy it is to maintain
- Patch to OpenBSD's own files: none.
- Own code that ships: none.
- Work repeated: revisit AJ, AK, X, AV and BC when money is available; none has a date (results.md line 42).
- Keys or secrets added: none.
- Breaks without notice: nothing; all the work is still to do when tokens arrive.
- Automated test: no new one; the existing broker refusal covers it.
