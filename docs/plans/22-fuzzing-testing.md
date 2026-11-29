# 22 Fuzzing & test infrastructure
**Scope:** syzkaller, AFL/libFuzzer, regress suites, sanitizers, CI.
**Decisions:** every parser/driver/syscall/ioctl has a fuzz target before tier-1; regress tests required for every security fix (regression-test-per-CVE rule); continuous fuzzing; sanitizer builds in CI; rump enables userspace driver/FS fuzzing.
**Tests of the tests:** mutation checks that old known bugs (see research docs) are caught.
