# R11, the loader verifies the kernel. Option A (hashes compiled into the loader): results

Branch `trial/r11l-hash-in-loader`: test plan `17de337`, implementation `edbf435`, `a99d366` (`kv_fchmod`, test driver), `21d8f14`, `a41df84`. Logs are under `build/trials/r11l-hash-in-loader/build/logs/`. Drivers: `chain-old-1.out` (old loader controls), `chain-new-1.out` (new loader). Every console log named below is in the same directory.

**Driver checks marked FAIL are not all failures.** The `*-verified` checks of `loader-test.py` failed to find the loader's "verified" line, but the consoles show it (`loader-k1a-…`: `PukaraBSD: sr0a:/bsd verified: bsd.mp … sha256 5b1a5000…`). Each case below is judged from the console, as the plan says.

## Results
| Case | Result | Evidence |
|---|---|---|
| K1a `/bsd` by countdown | PASS | `loader-k1a-20261203T105538Z`: verified as `bsd.mp`; all 33,453,027 bytes loaded from the verified copy; banner; root shell; `kern.version` GENERIC.MP |
| K1b `boot /bsd.base` | PASS | `loader-k1b-…`: banner, login. The verified line for `bsd` (`c3e8cd86…`) is in `loader-k2-…` |
| K1c `boot /bsd.rd` | PASS | `loader-k1c-…`: the installer's first question. The verified line for `bsd.rd` (`ea78af06…`) is in `loader-k4f-listed-…` |
| K2-control (old loader, tampered `/bsd`) | PASS | `chain-old-1.out`: banner `1983` |
| K2 tampered `/bsd` refused | PASS | `loader-k2-20261203T105041Z`: `REFUSED`, sha256 `c4ef5371…`, "Turning timeout off", nothing started in 180 s |
| K2b recovery `boot /bsd.base` | PASS | verified; banner `1982`; root shell |
| K3-control | PASS | old loader reaches OpenBSD's installer from `/bsd.openbsd` |
| K3 `/bsd.openbsd`, `/bsd.evil` | PASS | two refusals with hashes `40cddcb7…` and `c4ef5371…` |
| K4a `set image`, K4b `set device`, K4c `sr0a:` | PASS | refusals, `chain-new-1.out` |
| K4d `esp:/evil.bsd` | BLOCKED | The old-loader control fails too: `open esp:/evil.bsd: No such file or directory`. The test setup did not put the file where the loader looks, so this does not test the check |
| K4e `sr0b:` raw | BLOCKED | The control fails too: `failed(6)`. The tampered kernel was not readable as a raw kernel |
| K4f tampered `/bsd.upgrade` | BLOCKED | The control boots it (`1983`). With the new loader the console shows no switch to `/bsd.upgrade`: `/bsd`, also tampered on that layer, is refused instead. No tampered banner, but the upgrade path was not exercised |
| K4g `/etc/boot.conf` | BLOCKED | The control boots `/bsd.evil` (`1983`). With the new loader the console shows `/bsd` chosen and refused, not `/bsd.evil`, so boot.conf's command is not shown to have run. No tampered banner |
| K4h settings, then `boot /bsd.evil`; `set timeout` | PASS | still refused |
| K4f-listed (own: `bsd.rd` as `/bsd.upgrade` runs once) | FAIL | `loader-k4f-listed-…` and `…-second-…`: verified and started, but `fchmod a-x sr0a:/bsd.upgrade: failed`, and the second boot switches to `/bsd.upgrade` again. A real upgrade would loop. The logs do not show which loader build was installed |
| K4x (own) `boot -d` | PASS (finding) | ddb reached with a listed kernel. Kernel memory can be written after the loader's check. That is the kernel's to close, not the loader's |
| K5a unsigned / K5b hash table changed | PASS | `boot-test-…-K5a`, `-K5b`: Access Denied, no `boot>` |
| K5c signed | PASS | `boot>` |
| K5d old signed loader | PASS (gap) | accepted: rollback to a loader that verifies nothing |
| K5e old loader in `dbx` / K5f new loader with that `dbx` | PASS | refused / accepted. Revocation through `dbx` closes the gap |
| K6 lines | recorded | 235 non-blank, non-comment lines (324 in all), patch 0201 |
| K6 size | recorded | 169,398 B unsigned and 171,448 B signed, against 153,088 and 155,136 |
| K6 boot delay | NOT RUN (budget) | The three-boot comparison was not run, and the hash-phase timestamps were not parsed (`booting_to_verified_s` is null). Single runs, booting to entry: new 8.11 s (`/bsd`) and 9.98 s (`/bsd.base`); old 6.61 to 10.69 s |
| K6 steps per update | NOT RUN (budget) | |
| K7 repeatable build | FAIL | The objects are identical, but the EFI files differ in 3 bytes: the PE TimeDateStamp and CheckSum (objcopy's clock) |
| K8 `make-release.py --loader` | NOT RUN (budget) | |
| K9 loaded from the verified copy | PASS | `loaded N bytes from the verified copy of M` on every boot. No other source is reported |

## Rubric
- **Security**: every path tested (countdown, typed path, `set image`, `set device`, device prefix, settings) refuses a changed or foreign kernel, fails closed with the timeout off, and does not fall back. The list is covered by Secure Boot (K5b). Open: the ESP, raw-partition, upgrade and boot.conf paths were not shown (K4d to K4g BLOCKED). Rollback to the old loader needs a `dbx` entry (K5d to K5f).
- **Soundness**: the kernel is read once and loaded from the hashed copy (K9, by design). The `/bsd.upgrade` handling is wrong as tested (K4f-listed): the execute bit is not cleared, so an upgrade would repeat.
- **Fitness**: small (235 lines, +16 KB). Every kernel change needs a newly built and signed loader. The build is not yet byte-repeatable (K7).

**Recommendation:** adopt, after fixing the `/bsd.upgrade` fchmod (K4f-listed) and re-running K4d to K4g with working setups.
