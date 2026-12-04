# R5, option 2: unlisted code on the host after an approval. Results

Status: **no runtime evidence**. Implementation 1eabdc1 and fix 0bb6e09 are
committed and the release was built (`--source-commit 0bb6e09`), but the
image build stopped at the installer, so no guest ever ran the tests.

## What ran

| Step | Result | Evidence (trial's git-ignored `build/logs/`) |
|---|---|---|
| Medium (builder job) | PASS | `r5-make-image-all.out`: 231 s, checks of the result passed |
| Installer | FAIL | `r5-make-image-all.out`: waited 1800 s for the Install/Upgrade/Autoinstall/Shell prompt; `pukara-install.console.log` ends at `boot> bootimage` after the console switch to com0 |

The cause of the installer stop is not diagnosed. The same harness built option 1's image
(`r5-dev-cell`) earlier the same day (06:04); a rerun without a diagnosis was not started.

## Test cases

| Test | Result | Evidence |
|---|---|---|
| H1 approved program runs after the reboot; unapproved does not | BLOCKED | no image |
| H2 what approved code reaches on the host | BLOCKED | no image |
| H3 develop-run loop (new approval, reboot) | BLOCKED | no image |
| H4 one approval, then anything | BLOCKED | no image |
| H5 failure paths of the approved list | BLOCKED | no image |

Test scripts (ea212c4) exist for all five; none has run.

## Rubric assessment

- **Security**: not measured. By design, approved code runs on the host with the person's
  full host reach (what H2 and H4 would quantify), so the option is weaker than a cell on
  any test where a cell holds; no evidence here changes that.
- **Soundness**: the implementation is untested in a guest.
- **Fitness**: not measured. By design each change needs an approval and a reboot (H3).
