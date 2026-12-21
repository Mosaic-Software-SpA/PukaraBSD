# R11, the loader verifies the kernel. Option B (a signed kernel list): results

Branch `trial/r11l-signed-list`: test plan `d561159`, implementation `9b30cb3`, build fix and list cases `53cf1ed`.
Run on 6 December 2026, TCG with OVMF Secure Boot and the trial's test keys. Logs (not tracked) are under
`build/trials/r11l-signed-list/build/logs/`; the driver's JSON records under `build/trials/r11l-signed-list/build/work/loader-evidence/`.

## How it was run
- The loader was built in the builder guest (`kbuild scripts/alpha/build-loader.sh --key pukara-test-kernels.pub --floor 2`).
  First build failed at link time: `kernlist.c` called `strchr`, which the loader's libsa lacks; replaced by a loop.
  Second build passed. Unsigned 196,436 bytes; signed (`sbsign`, test `db.key`) 198,488 bytes (alpha: 153,088 / 155,136;
  option A: 169,398 / 171,448).
- Installed into the trial image in one `--single-user --persist` session (ESP and `/usr/mdec`), with the good list
  `/etc/pukara/kernels.sig` (sequence 2, listing bsd.mp, bsd, bsd.rd). No full image build.
- Each case boots a throwaway layer. Tampered kernels never reached the trial image. Refusals are judged from the
  loader's console lines, with a 30 s (K2: 180 s) watch for any automatic boot.
- Test fault: a single-user prep boot over the tampered layer stalls at `boot>` (the new loader refuses its `/bsd`).
  The list layers were therefore prepared over the trial image in one session (`loader-test/prep-list.sh`).

## Results
| Case | Result | Evidence (console log, line) |
|---|---|---|
| K1a countdown boots listed `/bsd` (bsd.mp), to login | PASS | `loader-k1a-20261206T193441Z.console.log:14` verified, `:19` banner |
| K1b, K1c | NOT RUN (`/bsd.base` booting is shown by K2b) | |
| K2 tampered `/bsd` refused, timeout off, nothing in 180 s | PASS | `loader-k2-20261206T193608Z.console.log:15` |
| K2b `boot /bsd.base` after refusals boots | PASS | `loader-k2-20261206T193608Z.console.log:120` |
| K3 unlisted `/bsd.openbsd` (OpenBSD's genuine bsd.rd), `/bsd.evil` refused | PASS | `loader-k2-...:23`, `:30` |
| K3a list message changed by one byte: `/bsd` and genuine `/bsd.base` refused | PASS | `loader-k3a-20261206T194726Z.console.log:12`, `:17` |
| K3b list signed with another key (lists bsd.evil) | PASS | `loader-k3b-20261206T194839Z.console.log:12`, `:17` |
| K3c right key, sequence 1 below floor 2 (lists bsd.evil) | PASS | `loader-k3c-20261206T194950Z.console.log:14`, `:21` |
| K3d no list | PASS | `loader-k3d-20261206T195102Z.console.log:12`, `:17` |
| K3e right key, no purpose line (lists bsd.evil) | PASS | `loader-k3e-20261206T195214Z.console.log:12`, `:17` |
| K6u positive control of K3b/c/e: a new list (sequence 3) lists bsd.evil; same loader boots it | PASS | `loader-k6u-20261206T195326Z.console.log:14`, `:19` (banner 1983) |
| K4a-e, K4h (`set image`, `set device`, `sr0a:`, `esp:`, raw `sr0b:`, settings, `set timeout`) | PASS | `loader-k2-...:38` to `:113` |
| K4d own part (signed list copied to the ESP), K4f, K4g, K4x | NOT RUN | |
| Old-loader controls (K2-control, K3-control) | NOT RUN here; option A's trial ran them on the same image | |
| K5 Secure Boot cases | NOT RUN | |
| K6 costs | sizes above; patch 2,118 lines (trial-metrics); timing NOT RUN | |
| K7, K9 | NOT RUN (K9 partly: "loaded from the verified copy" at `loader-k1a-...:16`) | |

## Rubric
- **Security**: every decisive case refused, each with a positive control in the same boot or the same image: a tampered
  kernel, unlisted kernels, a changed list, another key, an old list, no list, a signed non-list. The added risk
  is shown by K6u: whoever holds the kernel-list key decides what boots, with no change to the loader.
- **Soundness**: Ed25519 and a list parser run before the kernel on input from the disk. They worked in every case run.
- **Fitness**: new kernels need only a new signed list (K6u). PukaraBSD does not update kernels between releases today.

**Recommendation:** works as designed. Prefer option A while kernels change only with releases; keep B for when they
change between releases, and guard the list key as a release key. (Written before the [comparison](../comparison.md), which recommends B now; decision CQ took B.)
