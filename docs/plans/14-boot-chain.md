# 14 Boot chain
**Scope:** firmware handoff, bootloader, kernel signing, secure/measured boot, rootfs integrity.
**Upstream:** OpenBSD boot, signify; NetBSD boot code as reference only (decision A).
**Decisions:** signed kernel+bootloader verified at boot; measured boot into TPM; no boot-time interactive overrides in secure mode; relinking is verified and signed as set out in decision U below.
**Tests:** tamper tests, rollback protection tests.
**Requirement (2026-11-30):** every link step is signed and verified at every stage, from build to boot to run time. No stage may load or execute a linked object whose inputs and output it has not verified.
**Why this is hard:** OpenBSD relinks the kernel after each boot and relinks libc, libcrypto and ld.so at each boot, in random object order (`etc/rc` `reorder_libs`, `libexec/reorder_kernel`). The result is unique per machine, so no vendor signature can cover it, and the stock bootloader does not verify `/bsd` at all.
**Decision U (2026-11-30): option 1, with option 2 where there is no TPM.** Options considered:
1. *Verify inputs, sign outputs locally.* The relink kit (objects, linker script, makefile) is covered by a vendor-signed manifest. The relinker verifies every input against it, links, then signs the output with a machine key held in the TPM. The key is usable only during an early-boot stage; a PCR is extended afterwards so nothing running later, including root, can sign. The bootloader verifies the local signature. Keeps per-boot uniqueness; needs a TPM and moves kernel relinking into early boot.
2. *Vendor-signed pool.* Ship N pre-linked, vendor-signed variants and pick one at random. Pure vendor signatures and attestable measurements; limited diversity and larger downloads.
3. *No relinking.* One reproducible signed kernel and libraries. Simplest to verify and attest; gives up link-order randomization, so every install shares the same code layout.
4. *Randomize in the bootloader.* The bootloader verifies the signed kit and shuffles it in memory at every boot. Nothing unsigned is ever on disk; puts a linker into the bootloader.
**Stages under decision U:**
1. *Build:* reproducible objects; the relink kit and every base file are listed in a manifest signed with the offline release key.
2. *Install and update:* the installer and updater verify the manifest signature and every file against it before writing.
3. *Relink (early boot):* the relinker verifies each input object against the signed manifest, links, and signs the output with a machine key held in the TPM. A PCR is then extended so the key cannot be used again until the next boot, by anyone.
4. *Boot:* the bootloader verifies the kernel's signature (machine key for a relinked kernel, release key for a pool or recovery kernel) and refuses anything else. Measurements go into the TPM.
5. *Run time:* the kernel verifies executables and libraries when they are loaded (plan 21, decision K as revised).
**Without a TPM:** the machine boots a kernel chosen at random from a pool of release-signed variants, and libraries are not relinked locally.
**New work this requires:** OpenBSD's `tpm(4)` is "just enough to tell the TPM to save state before a system suspend" (`sys/dev/acpi/tpm.c`); it has no command interface. The bootloader verifies nothing today. Both must be written. Plan 08's TPM-sealed disk keys depend on the same driver.
