# Trial r11-fail-closed: results

Implementation: commit 0ddc4bc on trial/r11-fail-closed. Only the
**baseline** run (current alpha image, throwaway layers) was done; the
static pukara-kctl, the new image and `fc-run.py new` were not. Every
"new" result below is therefore NOT RUN (budget). Evidence:
`build/logs/fc-baseline-20261203T054556Z.txt`, `build/logs/fc-baseline-run.out`,
consoles `build/logs/session-20261203T054556Z-fc-baseline-b*.console.log`.

| Test | New image | Baseline (shows the gap) |
|---|---|---|
| FC-0 | NOT RUN (budget) | login, mode=enforce hashes=798, unlisted probe refused |
| FC-1 | NOT RUN (budget) | bad signature: boots to login, mode=off, UNLISTED-PROGRAM-RAN |
| FC-2 | NOT RUN (budget) | malformed line: login, mode=off, UNLISTED-PROGRAM-RAN |
| FC-3 | NOT RUN (budget) | kctl missing: login, UNLISTED-PROGRAM-RAN |
| FC-4 | NOT RUN (budget) | kernel refused batch (EINVAL): login, mode=off, UNLISTED-PROGRAM-RAN |
| FC-5 | NOT RUN (budget) | load refused (EPERM): login, enforce kept with 799 hashes |
| FC-6 | NOT RUN (budget) | root-chosen non-verifying kernel boots to login at securelevel 2; unlisted program runs |
| FC-7 | NOT RUN (budget) | mode off: login, UNLISTED-PROGRAM-RAN |
| FC-8 | NOT RUN (budget) | run; result lines not summarised in the log grep, see the log |
| FC-9, FC-10, FC-11, FC-13 | NOT RUN (budget) | not part of baseline |
| FC-12 | NOT RUN (budget) | FC-12b: planted libc after close is refused ("not immutable") |

Plan deviation noted in progress.md: the alpha list (919 lines) is one
batch of 1,024, so FC-4's bad line sits inside the only batch.

## Rubric (static)
- **Security:** high value. The baseline proves every listed failure
  fails open today; the design turns each into a stop before any daemon.
- **Soundness:** plausible but unproven: a patched /etc/rc derived from
  base, a static kctl, moved savecore/acpidump and securelevel=1 in rc
  are all untested on a booted image. Risk of an unbootable image.
- **Fitness:** fits plan 26; changes boot-test's fallback expectation.

**Recommendation:** adopt with changes: only after the new-image FC run passes.
