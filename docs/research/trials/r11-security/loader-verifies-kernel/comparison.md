# R11, the loader verifies the kernel: option A against option B

- A, hashes compiled into the loader: `hash-in-loader/results.md` (branch `trial/r11l-hash-in-loader`).
- B, a signed kernel list: `signed-list/results.md` (branch `trial/r11l-signed-list`).

| | A: hashes in the loader | B: signed list |
|---|---|---|
| Runtime evidence | K1, K2, K3, K4a-c, K4h, K5, K9 pass. K4d-g blocked by setup. K4f-listed fails (upgrade repeats) | none; NOT RUN (budget) |
| Code in the loader | 235 lines | patch of 2,111 lines, most of it unchanged copies of signify code (Ed25519) |
| Trusted parts before the kernel | SHA-256 and a table | SHA-256, Ed25519, a list parser, a sequence floor |
| New kernel | new loader, newly signed | new list signed with the kernel key |
| Rollback | old loader: `dbx` (shown) | old loader: `dbx`; old list: sequence floor (not tested) |
| Key to protect | the Secure Boot key only | also the kernel-list key |

## Verdict
**Option A.** It is the only option with runtime evidence. It puts less code before the kernel and adds no second signing key. Its cost is that every kernel change needs a newly signed loader. Today kernels change only with a release, which also rebuilds the loader, so that cost is small. Before adoption, fix A's `/bsd.upgrade` handling and re-run K4d to K4g. Look again at B if kernels come to be updated between releases, and run its test plan before any change.
