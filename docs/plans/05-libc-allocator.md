# 05 libc & allocator
**Scope:** malloc (guard pages, canaries, randomization, junk), arc4random, string APIs, stdio, format strings, ld.so.
**Upstream:** OpenBSD libc, ld.so.
**Lessons:** double free in fts_read (18057e8141), integer overflow classes -> reallocarray.
**Decisions:** malloc options (C, F, G, S-equivalent) on by default; no unsafe str*/sprintf in base (lint-banned); FORTIFY-style checks; ld.so RELRO + BIND_NOW; no LD_PRELOAD for privileged/pledged/agent-class processes.
**Compat:** POSIX conformance retained; NetBSD libc extras only if audited.
**Tests:** malloc stress, fuzz libc parsers, banned-function lint.
