# 23 Build & release engineering
**Decisions:** reproducible builds; signed releases with offline keys; SBOM per release; hermetic CI; two-person review for security-critical paths; dependency pinning; release artifacts published to a transparency log.
**Ownership (decision N, 2026-11-30):** we own release engineering: our own builds, keys, errata rebuilds and release merges (decision B). OpenBSD's binary patches are built for its binaries and cannot be reused. **First milestone:** rebuild an unmodified OpenBSD release reproducibly and sign it with our keys, before any divergence.
**Deferred:** how binaries and installable images are distributed is decided only once the full operating system is ready to go live. Until then the project publishes source and documents only.
