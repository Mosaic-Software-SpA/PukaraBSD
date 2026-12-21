# R8 (laptops), option 2 (no suspend, no hibernation, as written): assessment

| | Rating (1 to 5) | In one line |
|---|---|---|
| Security | 3 | `zzz` and `ZZZ` refused as root at securelevel 2 with a control; lid, button and real hardware not run |
| Ease of implementation | 3 | One small kernel patch (83 lines); worked on its first good build |
| Ease of maintenance | 3 | Small patch to subr_suspend.c and acpi_apm.c, files that rarely change |

## How secure the method is
- `ZZZ` refused as root at securelevel 2 with a kernel log line; on the alpha kernel the same script enters hibernation (L1-K and control, `results.md`).
- `zzz` refused the same way (L3, `results.md`).
- Raw and block `dd`, and `disklabel`, to a removable disk refused at securelevel 2; the `dd` control at securelevel 0 succeeds (L4f, L4c).
- The `disklabel` control is weak (I/O error), as `comparison.md` says.
- L4b: a FAT disk that is not the ESP mounts read-write. Measured on option 2's kernel only (option 1 did not run L4); the stock image is expected to behave the same, so it is likely a gap of both options, not of this patch (`docs/research/trials/r8-laptops/comparison.md`).
- Not run: lid and power-button triggers (they reach the same function by analysis), L4a, L4d, L4e.
- Never run on a real laptop: no real S3 or S4 was refused. This keeps the rating at 3.

## How easy it was to implement
- Size: openbsd-patch +83 -0; image, tools, build 0; docs +226 (trial-metrics). Four commits.
- Fault: `builder.qcow2` missing from a trial layer; built with `PUKARA_BUILDER=clean` (test harness).
- Fault: `signify` refuses the trial's linked `.sig` files (test harness).
- No fault in the patch: it applied, built (434 s) and refused on first boot.
- Still not shown: refusal on real S3, S4, lid and power button.

## How easy it is to maintain
- Patch to OpenBSD's files: 83 patch lines (0102), in `sys/kern/subr_suspend.c` and `sys/dev/acpi/acpi_apm.c`.
- Own code that ships outside the kernel: none.
- Per release: refit one small patch and rebuild the kernel.
- Keys or secrets: none.
- A new sleep path that bypasses `sleep_state()` would not be refused; only the trial's L1-K and L3 runs would show it.
- Automated test: the trial's chain script, not yet in the release tests.
