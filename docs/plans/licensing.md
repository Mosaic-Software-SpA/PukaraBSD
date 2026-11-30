# Licensing
- **Our own work (decision Y, 2026-11-30):** everything written for this repository, code and documents, is under the ISC licence (`LICENSE` at the repository root), copyright Mosaic Software SpA, the owner of this operating system. Keep ISC for all source added here. Commits carry a `Signed-off-by` line certifying the Developer Certificate of Origin. Imported code keeps its original licence and headers.
- Base: BSD-2/3, ISC, MIT, public domain only. Preserve all headers.
- Toolchain exception: LLVM is Apache-2.0 with LLVM exceptions and is already in OpenBSD base. Rust and its standard library are offered under MIT or Apache-2.0; we take them under MIT. Vendored crates must be available under a base-permitted licence (decision W).
- Excluded from base: GPL, LGPL, CDDL (e.g. ZFS/dtrace) - reviewability/compat of license; build tools separate.
- Process: license scan in CI; imports require NOTICE entry.
- Firmware blobs: separate package, redistribution terms checked, hash-pinned.
