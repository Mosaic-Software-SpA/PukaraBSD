# R6, option 1 (the curated set pre-listed in the release): results

Trial tree `build/trials/r6-prelisted`, branch `trial/r6-prelisted`, from d48e75f.
Status: **implementation in place (work in progress); host-side evidence only; no guest test has run.**

## What exists

- Commit 21ab132: `scripts/alpha/pkglist.py`, `make-release.py --curated`, `rc.securelevel` loading the curated
  list, a `boot-test.py` change, and 31 curated lines in `upstream/SHA256.lock`.
- `notes/fetch-curated.log`: 36 packages fetched, "signed and locked", rc=0.
- `notes/make-release-opt1.log` and `notes/make-release-repro.log`: both runs `ok`, the same kernels
  (bsd.mp 5b1a5000..., bsd c3e8cd86...), but different site sets (2ed10f7d... and bc17d59b...). The logs do not
  show whether the inputs of the two runs were the same, so this is recorded, not judged; it needs a check
  before the release step is called reproducible.
- `notes/make-image-opt1.log`: the first image build failed (rc=1) before any guest: `install80.img does not
  verify` (the symlinked `SHA256.sig` refused by signify's `O_NOFOLLOW`; `notes/progress.md` records the fix,
  copying the real files).
- `notes/make-image-opt1-run2.log`: the one run started for this write-up (`make-image.py all`, under `vmslot`).
  At the time of writing it had passed the earlier failure (install image and release verify) and was still
  running. It builds the image only; it runs none of the tests below.
- `build/logs/` is empty.

## Per test

| Test | Result | Evidence |
|---|---|---|
| K1 curated package runs without reboot | NOT RUN | no image yet |
| K2 outside the set refused | NOT RUN | as K1 |
| K3 one byte changed refused | NOT RUN | as K1 |
| K4 immutability precondition | NOT RUN | as K1 |
| K5 root attacker, unrequested interpreter | NOT RUN (guest part); quantification partly available | 508 listed files would become runnable from 36 packages; the split into programs, interpreters etc. was not computed |
| K6 removal and update | NOT RUN | as K1 |
| K7 costs | (a) PARTIAL; (b)–(e) NOT RUN | (a) `notes/curated-pkglist.err`: 24,030 files in the set, 508 listed (`notes/curated-lines.txt`, 508 lines); distinct hashes not counted |
| K8 curated list failure path | NOT RUN | as K1 |
| K9 where hashes come from | (a) PASS; (b) NOT RUN | `notes/curated-pkglist.err`: all 36 packages "@sha equal to the bytes for all", no mismatch |
| C1 class question | NOT RUN | as K1 |
| G1 gate | NOT RUN | as K1 |

## Rubric assessment

- **Security:** the hash source is sound on the host (K9a). By design the option fails K5's question: any of
  the 508 listed files, including the interpreters `python3.14` and `node`, can be installed and run by root at
  securelevel 2 without a reboot. That is the cost this option accepts; it is not measured in a guest.
- **Soundness:** release and list generation work (`make-release.py: ok`). The differing site sets between two
  release runs are unexplained. Nothing on the enforcement path (K1–K4, K8) has been observed.
- **Fitness:** small list (508 lines against the 65,536 limit), no reboot for curated packages, one signing step
  folded into the release. Load time and run time are not measured.
