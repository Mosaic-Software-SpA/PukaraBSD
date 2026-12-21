# R6, option 1 (the curated set pre-listed in the release): results

Trial tree `build/trials/r6-prelisted`, branch `trial/r6-prelisted`, from d48e75f.
Status when first written: **implementation in place (work in progress); host-side evidence only; no guest test had run.** The guest runs of 2026-12-06 came after; the table below cites them.

## What existed before the runs of 2026-12-06

- Commit 21ab132: `scripts/alpha/pkglist.py`, `make-release.py --curated`, `rc.securelevel` loading the curated
  list, a `boot-test.py` change, and 31 curated lines in `upstream/SHA256.lock`.
- `notes/fetch-curated.log`: 36 packages fetched, "signed and locked", rc=0.
- `notes/make-release-opt1.log` and `notes/make-release-repro.log`: both runs `ok`, the same kernels
  (bsd.mp 5b1a5000..., bsd c3e8cd86...), but different site sets (2ed10f7d... and bc17d59b...). The logs do not
  show whether the inputs of the two runs were the same, so this is recorded, not judged; it needs a check
  before the release step is called reproducible. (Since explained: the repeat release ran without `--curated`; see the rubric.)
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
| K1 curated package runs without reboot | PASS | `build/trials/r6-prelisted/build/logs/session-20261206T022529Z-r6k2.console.log`:197 (`rg --version`, rc=0, securelevel 2, multi-user, no reboot). `vexec-status` lines missing: the script called `pukara-kctl` without its path |
| K2 outside the set refused | NOT RUN | as K1 |
| K3 one byte changed refused | (a) PASS | `build/trials/r6-prelisted/build/logs/session-20261206T022529Z-r6k2.console.log`:200 control (exact immutable copy runs), :201 one-byte-changed copy refused, errno 1 |
| K4 immutability precondition | (a) PASS | `build/trials/r6-prelisted/build/logs/session-20261206T022529Z-r6k2.console.log`:204 listed `lz4` refused before `chflags schg`; :211 runs once flagged. `lz4c`/`lz4cat`/`unlz4` are hard links, so the second chflags fails at securelevel 2 (harmless) |
| K5 root attacker, unrequested interpreter | PASS (expected outcome: they run) | `build/trials/r6-prelisted/build/logs/session-20261206T033907Z-r6k3.console.log`:193 `python3.14 -c` runs, :199 `node -e` runs; both installed with `pkg_add` and flagged as root at securelevel 2, no reboot. `ctypes` did not finish in 180 s (:196 Alarm clock): vexec refused python's mmap of a non-immutable file (:202, libffi's closure mapping, likely), and python retried, about 119,000 refusals. First run r6k2 hung an hour at that call. Quantification: 508 listed files from 36 packages; the split by kind not computed |
| K6 removal and update | (a) FAIL to remove, as feared | `build/trials/r6-prelisted/build/logs/session-20261206T033907Z-r6k3.console.log`:215 after `pkg_delete ripgrep` at securelevel 2, `/usr/local/bin/rg` stays, `schg`; the package database forgets it. No control (unflagged removal) run |
| K7 costs | (a) PARTIAL; (b)–(e) NOT RUN | (a) `notes/curated-pkglist.err`: 24,030 files in the set, 508 listed (`notes/curated-lines.txt`, 508 lines); distinct hashes not counted |
| K8 curated list failure path | NOT RUN | as K1 |
| K9 where hashes come from | (a) PASS; (b) NOT RUN | `notes/curated-pkglist.err`: all 36 packages "@sha equal to the bytes for all", no mismatch |
| C1 class question | (b) shown, (a) NOT RUN | `build/trials/r6-prelisted/build/logs/session-20261206T033907Z-r6k3.console.log`:219 the writable, unlisted `rg.w` is refused in the host context. (a) did not run: wrong `cell-exec` arguments (:222 usage: needs cell uid gid); `tree` was not in the inputs |
| G1 gate | NOT RUN | as K1 |

## Rubric assessment

- **Security:** the hash source is sound on the host (K9a). By design the option fails K5's question: any of
  the 508 listed files, including the interpreters `python3.14` and `node`, can be installed and run by root at
  securelevel 2 without a reboot. That is the cost this option accepts, now observed in a guest (K5). Python's `ctypes` is a side effect: vexec refuses its non-immutable mapping, so ctypes hangs rather than failing cleanly. Removal of a flagged package at securelevel 2 leaves its files (K6a).
- **Soundness:** release and list generation work (`make-release.py: ok`). The differing site sets between two
  release runs are explained: the repeat release ran without `--curated` (`notes/make-release-repro.log` has no curated line). K1, K3a, K4a passed in a guest; K2, K8 and G1 not run.
- **Fitness:** small list (508 lines against the 65,536 limit), no reboot for curated packages, one signing step
  folded into the release. Load time and run time are not measured.
