# 12 Crypto libraries
**Scope:** LibreSSL-style TLS, libcrypto, signify, RNG, the policy on algorithms.
**Upstream:** OpenBSD libressl, signify, arc4random.
**Decisions:** TLS 1.3 only by default; remove legacy ciphers; key exchange as LibreSSL and OpenSSH ship it by default, with nothing accepted below the minimum strength of decision AI (plan 14), and every protocol and format of ours naming its algorithm so that one can be replaced by an update; constant-time review for all secret-dependent code; kernel RNG seeded from multiple entropy sources, persisted seed protected.
**Tests:** Wycheproof test vectors, dudect-style timing tests, KATs, fuzzing ASN.1/X.509 parsers.

**Lifecycle testing:** the [LibreSSL announcement](../research/openbsd-mailing-list-lessons.md) reported a double-free/use-after-free after `SSL_clear`; test reset, reuse, partial initialization and teardown sequences with memory instrumentation.
