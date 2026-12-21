# R11, the loader verifies the kernel: option A against option B

Written on 6 December 2026, after option B's loader was built and run for the first time. Both options ran on
the same alpha image, under QEMU with Secure Boot and the trials' test keys. The evidence is in each option's
`results.md`; every result below was read in the loader's own console output.

- **Option A, hashes in the loader** (`hash-in-loader/`): the hashes of the release's kernels are compiled into
  the loader, and Secure Boot covers the loader.
- **Option B, a signed list of kernels** (`signed-list/`): the loader carries a public key and a lowest
  sequence number; it starts only kernels named in a list signed with that key.

## Per test

| Test | Option A | Option B |
|---|---|---|
| A listed kernel starts (K1) | PASS: `/bsd`, `/bsd.base`, `/bsd.rd` | PASS: `/bsd` and `/bsd.base`; `/bsd.rd` not run |
| A changed `/bsd` is refused, and nothing starts by itself (K2) | PASS | PASS |
| An unlisted kernel is refused (K3) | PASS | PASS |
| Ways round at the `boot>` prompt: another image, device, settings (K4a to K4c, K4h) | PASS | PASS |
| A kernel on the EFI partition, or read from a raw partition (K4d, K4e) | BLOCKED: the test setup did not put the file where the loader looks | PASS: refused, because that device holds no signed list. A signed list copied there was not tried |
| `/bsd.upgrade` and `/etc/boot.conf` (K4f, K4g) | BLOCKED: the paths were not exercised | NOT RUN |
| A real `/bsd.upgrade` runs once (K4f-listed) | **FAIL**: it would start again on every boot | NOT RUN |
| The list itself: changed, signed with another key, older than the loader accepts, missing, or not a kernel list (K3a to K3e) | Not applicable: the list is inside the loader | PASS, all five; the genuine `/bsd.base` is refused too. Control: a newer signed list makes the same loader start the kernel it names |
| Secure Boot refuses an unsigned or changed loader (K5) | PASS. An old signed loader is still accepted until it is added to `dbx` | NOT RUN (the same mechanism) |
| The loader build repeats byte for byte (K7) | **FAIL**: 3 bytes differ (a time stamp and a checksum) | NOT RUN |
| Size of the change | 418 patch lines; the loader grows by 16 KB | 2,118 patch lines, copies of signify's code included; the loader grows by 43 KB |
| Keys | None added: Secure Boot's key covers the hashes | One added: the kernel-list key |
| For each new kernel | Build and sign a new loader | Sign a new list; the loader stays |

## Ratings (1 worst, 5 best; see `docs/research/option-ratings.md`)

| | Security | Ease of implementation | Ease of maintenance |
|---|---|---|---|
| Option A | 3 | 2 | 2 |
| Option B | 4 | 2 | 2 |

## Verdict

**On what ran, option B is ahead: every decisive case was refused, and nothing it ran failed.** The earlier
recommendation of option A rested on option B having no runs; that reason is gone.

What still speaks for option A is its design: a patch a fifth the size, and no extra key. With option B, whoever
holds the kernel-list key decides which kernels start, with no change to the loader; the control case shows
exactly that. With test keys and no budget for a hardware token, every extra key is a cost.

So the choice is:

- **Option B now**, if a working check is wanted soon. Guard the list key as the release key is guarded.
- **Option A later**, if one key fewer matters more. It first needs its `/bsd.upgrade` handling fixed, the
  four blocked cases run again with a working setup, and a repeatable build.

Whichever is chosen: an old signed loader must go into `dbx`, or rolling back to it stays possible (shown for
option A; option B shares the mechanism). Neither option's cost in boot time was measured.
