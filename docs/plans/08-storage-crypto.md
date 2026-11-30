# 08 Storage encryption & key management
**Scope:** softraid crypto / FDE, swap encryption, key storage, TPM/secure elements, hibernate image.
**Upstream:** OpenBSD softraid(4) CRYPTO, encrypted swap by default.
**Decisions:** FDE default in installer; swap always encrypted with ephemeral key. Tier 1 (decision AF): passphrase full-disk encryption exactly as OpenBSD ships it (softraid CRYPTO with `bcrypt_pbkdf`); TPM sealing to measured boot state is added when the TPM driver exists; suspend and hibernate are disabled, so no key outlives a power state change. Later, not tier 1: FIDO2 unlock (the bootloader has no FIDO support), an Argon2-class KDF, key wipe on suspend.
**Tests:** key-wipe tests, cold-boot assumptions documented.
**Dependency (2026-11-30):** TPM sealing needs a TPM 2.0 command driver that OpenBSD does not have; its `tpm(4)` only saves TPM state before suspend. The same driver is required by plan 14, decision U.
