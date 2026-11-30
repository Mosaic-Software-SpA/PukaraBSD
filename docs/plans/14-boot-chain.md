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
**Firmware trust (decision AD, 2026-11-30):** the OpenBSD bootloader verifies nothing and has no UEFI Secure Boot support. We use our own Secure Boot keys, enrolled in each machine's firmware, with no third-party signing authority in the chain. Costs: an enrolment step per machine, and providers that do not allow custom keys cannot run a verified boot.
**Key custody and algorithms (open, pending a read-only check of the card):** the intent is to hold the Secure Boot signing key on the maintainer's OpenPGP smartcard, where the private key cannot be exported. Constraints found so far:
- UEFI firmware in the field verifies RSA signatures (commonly RSA-2048) on boot images. The UEFI Forum presented a post-quantum plan with ML-DSA in April 2026 ([slides](https://uefi.org/sites/default/files/resources/UEFI%20PQC%20Webinar%2020260423_Final.pdf)), but that is a plan, not shipped firmware. The first link of the chain therefore cannot be post-quantum or post-RSA today, whatever key the card holds.
- OpenPGP gained post-quantum algorithms in RFC 9980 (June 2026), with ML-DSA-65 plus Ed25519 as the mandatory signature scheme. No search result showed an OpenPGP card applet implementing it; Yubico's post-quantum beta (from 2026-11-03) lists passkeys and PIV, not OpenPGP ([Yubico](https://www.yubico.com/pqc-beta-program)). Search excerpts only; not verified against vendor documents.
- Every link after the firmware is our own code (bootloader verifying the kernel, the kernel verifying executables, the updater verifying manifests), so those can use a hybrid of a classical and a post-quantum signature regardless of the card.
The card's actual algorithms and key attributes have not been read; the sandbox has no access to it. Nothing on the card is to be changed.
