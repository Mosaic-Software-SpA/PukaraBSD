# Trial r11k-vexec-lock: test plan

Written before the implementation. Track `r11k-`, branch `trial/r11k-vexec-lock`, made from `d48e75f` (not from the other two trials). The alternative is the alpha as it is, which is also the baseline of every test.

## The option, in the audit's words
Third audit, section 2.4: "Files are hashed with the kernel lock held". Section 4.2: "Hashing a file of up to 1 GiB runs under the kernel lock, without yielding." R11: "hash without the kernel lock".

## What it must achieve
While the kernel verifies a large file, other processes must not wait for it: not for the kernel lock (any system call that takes it, on any CPU), and not for the CPU the hash runs on (the kernel does not preempt itself). The verdict must not change: the same files pass and fail, with the same hash.

## First: how long do others wait on the alpha?
`vexec_check()` (`kern_pukara.c`) reads the file in 64 KiB pieces with `vn_rdwr()` and feeds each to `SHA256Update()`, up to `PUKARA_VEXEC_MAXFILE` (1 GiB), with the vnode locked, and never gives the kernel lock or the CPU away except where a read sleeps for the disk. Every caller holds the kernel lock: `execve` is not a `NOLOCK` system call (`syscalls.master`, 59), the ELF interpreter is loaded inside it (`exec_elf.c`), and `sys_mmap`, a `NOLOCK` call, takes `KERNEL_LOCK()` before it looks at the file (`uvm_mmap.c`, around the `vexec_check()` call).

The measurement: a file of zeros, immutable and not listed, as large as the free space allows up to 512 MiB, in `/usr/pukara/test-work` (`/tmp` is `noexec`). Every exec attempt hashes it in full and then refuses it ("not listed"): the same work as the first check of a listed file of that size. The largest listed files of the image are `/usr/bin/c++` (127 MB), `/usr/lib/libLLVM.so.10.0` (113 MB) and `/usr/bin/ld` (84 MB, all from the release sets); the first run of `c++` after a boot is measured too (VL-2b), but only once a boot, since it is cached afterwards. Meanwhile `vexec-latprobe` runs in a cell (not checked): it sleeps 1 ms, then calls `stat("/")`, which takes the kernel lock around `namei()` (`dofstatat()`, `vfs_syscalls.c`), over and over, and reports how late it woke (the CPU, or the wakeup path, was not free) and how long `stat` took (the kernel lock was not free).

## Is hashing without the kernel lock feasible on 8.0?
To be settled from the code before the implementation, and recorded in the results:
- The reads must keep the kernel lock: in 8.0 the buffer cache and the file system code have no locks of their own beyond the vnode lock and `splbio()`, and every system call that reaches them takes the kernel lock first.
- The hash itself needs only the buffer, the context on the stack and nothing shared.
- The kernel lock is already given up inside the loop whenever a read sleeps (`mi_switch()` releases it in full and takes it back, `sched_bsd.c`), with the vnode lock held. Releasing it around `SHA256Update()` in the same way opens no window that a sleeping read does not already open: what callers rely on across `vexec_check()` must already survive that.

## The design tried
Around each `SHA256Update()`: release the kernel lock in full (`__mp_release_all()`, as `mi_switch()` does) and take it back to the same depth afterwards; then `sched_pause(yield)`, which gives the CPU away when the scheduler has asked for it, as `uiomove()` and the page daemon do. The vnode stays locked, so the file cannot change between the pieces. If the code says this is not safe, the next best is measured instead: yielding alone, a smaller `PUKARA_VEXEC_MAXFILE`, or hashing ahead when the list is loaded.

## Environment
As in the other two trials: the trial's copy-on-write layer over the alpha image (encrypted root, Secure Boot, securelevel 2, vexec in `enforce`); baseline with the alpha kernel, trial with this branch's kernel copied over `/bsd` in a single-user boot. Runs with the session's default 2 CPUs, and with 1 CPU (`--smp 1`), where only yielding can help. The test, `prototype/kernel-tools/vexec-lock-test.sh`, runs as root; `vexec-latprobe` is compiled in the builder guest.

## Test cases
| ID | Steps | Expected on the trial kernel | Pass when |
|---|---|---|---|
| VL-0 | CPUs, file size, its SHA-256 computed in user space, mode, securelevel | | recorded |
| VL-1 (control) | the probe alone, 10 s | short waits | recorded: the idle worst case |
| VL-2 | one exec attempt of the big file (cold), one more (warm), timed | refused, "not listed" | both refused; the time is the cost of the hash |
| VL-2b | the probe for 15 s; after 2 s, the first `/usr/bin/c++ --version` of the boot (listed, 127 MB), timed | it runs; the probe's waits as in VL-3 | `c++` runs; the waits are recorded with VL-3's limits |
| VL-3 | the probe for the length of 3 attempts and 6 s more; after 2 s, 3 attempts in a row | the probe's worst `stat` and worst wakeup stay near VL-1 | 2 CPUs: worst `stat` and worst wakeup under 100 ms; 1 CPU: worst wakeup under 500 ms |
| VL-4 | the kernel's log lines for the attempts | "not listed, sha256" with the value of VL-0 | every attempt logged with the right hash |
| VL-5 | two attempts at once, with 100 runs of `/usr/bin/true` beside them | both refused with the right hash; every `true` runs | all |
| VL-6 (regression) | the image's own `vexec-test.sh` and `cells-test.sh` | pass | both print "all checks passed" |

On the baseline VL-3 is expected to fail: `stat` waits for the whole hash of a piece set, and on 1 CPU the probe waits for whole attempts.

## What cannot be tested here
- **A listed file of 1 GiB** (the limit): the image lists none larger than 127 MB; the unlisted file does the same hashing work, and the size is scaled as space allows. Times scale with size.
- **Real hardware**: the guest's CPUs are QEMU's; the times are relative, alpha against trial on the same host.
- **Exactly which other paths waited**: the probe stands for any system call that takes the kernel lock; no kernel profiling is available in the image.
