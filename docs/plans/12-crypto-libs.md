# 12 Crypto libraries
**Scope:** LibreSSL-style TLS, libcrypto, signify, RNG, post-quantum.
**Upstream:** OpenBSD libressl, signify, arc4random.
**Decisions:** TLS 1.3 only by default; remove legacy ciphers; hybrid PQ key exchange when standardized; constant-time review for all secret-dependent code; kernel RNG seeded from multiple entropy sources, persisted seed protected.
**Tests:** Wycheat/dudect-style timing tests, KATs, fuzzing ASN.1/X.509 parsers.
