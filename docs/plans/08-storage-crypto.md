# 08 Storage encryption & key management
**Scope:** softraid crypto / FDE, swap encryption, key storage, TPM/secure elements, hibernate image.
**Upstream:** OpenBSD softraid(4) CRYPTO, encrypted swap by default.
**Decisions:** FDE default in installer; swap always encrypted with ephemeral key; keys wiped on suspend/hibernate; TPM sealing to measured boot state when available; passphrase+FIDO2 unlock; Argon2-class KDF.
**Tests:** key-wipe tests, cold-boot assumptions documented.
