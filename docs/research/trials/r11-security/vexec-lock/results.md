# Trial r11k-vexec-lock: results

Branch `trial/r11k-vexec-lock`, from `d48e75f`: test plan, test and implementation `2468d6b` (patch 0101 and `prototype/kernel-tools/vexec-lock-test.sh`). The alternative is the alpha as it is.

## Verdict
Adopt: with the kernel lock released around each `SHA256Update()` and a `sched_pause()` after it, others wait at most about 25 ms with 2 CPUs and 200 ms with 1 (VL-3 passes on 1 and 2 CPUs where the alpha fails), and every verdict and logged hash is unchanged.

## Is hashing without the kernel lock feasible on 8.0? Yes, for the hash; not for the reads
Line numbers are those of the patched 8.0 tree (`build/work/ksrc/sys`).
- **Every caller holds the kernel lock.** `execve` is not a `NOLOCK` call (`kern/syscalls.master:144`, entry 59), so the system call entry takes the lock; `check_exec()` calls `vexec_check()` after `VOP_OPEN()` and before reading the header (`kern/kern_exec.c:240`); the ELF interpreter is checked inside the same call (`kern/exec_elf.c:383`). `sys_mmap` is `NOLOCK` (`syscalls.master:126`) but takes `KERNEL_LOCK()` for any file mapping (`uvm/uvm_mmap.c:293`) before `vexec_check()` (`uvm_mmap.c:381`).
- **The reads must keep it.** `vn_rdwr()` → `VOP_READ()` → the FFS read path → `bread()`/`getblk()`/`biowait()` (`kern/vfs_bio.c:335`, `:858`, `:1103`): the buffer cache and file system code of 8.0 have no locks of their own beyond the vnode lock and `splbio()` (`vfs_bio.c:230`, `:591`); they rely on the kernel lock, as every system call that reaches them takes it first (for example `dofstatat()`, `kern/vfs_syscalls.c:2024`). Neither `vfs_vops.c` nor `vfs_bio.c` asserts it; it is a convention, which the trial does not change.
- **The hash needs nothing shared**: the SHA-256 context is on the stack, the 64 KiB buffer is the call's own.
- **Releasing the lock around the hash opens no new window.** Inside the same loop the lock is already given up whenever a read sleeps for the disk: `mi_switch()` releases it in full and takes it back to the same depth (`kern/sched_bsd.c:362-363`, `:443`; the same pattern in `kern/kern_synch.c:144-145`). The vnode lock stays held across the whole file in both cases, so the file cannot change between pieces, and whatever a caller relies on across `vexec_check()` must already survive a release.
- **Yielding**: the kernel does not preempt itself; long kernel loops give the CPU away with `sched_pause()` (`kern/kern_subr.c:139` in `uiomove()`, `uvm/uvm_pdaemon.c:281`), which acts only when the scheduler has set `SPCF_SHOULDYIELD` (`sys/sched.h:208`).

So the implementation (`vexec_hash_chunk()`, `kern_pukara.c:423` of the trial tree) releases the kernel lock with `__mp_release_all()` around each `SHA256Update()` (`:429`), takes it back with `__mp_acquire_count()`, then calls `sched_pause(yield)` (`:436`). The reads keep the lock.

## Environment and evidence
The trial's copy-on-write layer over the alpha image (securelevel 2, `enforce`). Baseline on the alpha kernel; trial on this branch's kernel (`/bsd` sha256 `1bfcd4ae…`; alpha `5b1a5000…`), copied over `/bsd` in a single-user boot. Each run with the session's default 2 CPUs and again with `--smp 1`. `vexec-latprobe` sha256 `1c581425…`, compiled in the builder guest (`r11k-vexec-cache/build/work/helpers-out/`).

Logs, under `build/trials/r11k-vexec-lock/build/logs/`:
- `session-vl-baseline-smp2-20261203T103254Z.out`, `session-vl-baseline-smp1-20261203T103703Z.out` (alpha kernel);
- `session-vl-install-20261203T104120Z.out` (trial kernel copied to `/bsd`, alpha kept as `/bsd.alpha`, exit 0);
- `session-vl-trial-smp2-20261203T104159Z.out`, `session-vl-trial-smp1-20261203T104543Z.out` (trial kernel);
- the matching `*.console.log` files.

## Results
File: 512 MiB of zeros, sha256 `9acca8e8…` (VL-0, every run). Times in ms unless marked.

| ID | Baseline 2 CPU | Baseline 1 CPU | Trial 2 CPU | Trial 1 CPU | Result (trial) |
|---|---|---|---|---|---|
| VL-0 | recorded | recorded | recorded | recorded | PASS |
| VL-1 idle worst wakeup / stat | 24.7 / 1.9 | 25.7 / 1.2 | 22.7 / 1.2 | 28.8 / 1.0 | PASS (recorded) |
| VL-2 cold / warm attempt (s), refused | 29.3 / 16.0 | 20.9 / 9.2 | 28.0 / 13.1 | 25.1 / 10.4 | PASS |
| VL-2b `c++` runs; worst wakeup / stat | 27.7 / 14.6 | 56.7 / 119.9 | 38.7 / 4.0 | 111.0 / 52.0 | PASS |
| VL-3 worst wakeup / stat | 17106.8 / 14850.4 FAIL | 9563.6 / 0.6 FAIL | 25.4 / 3.4 | 200.3 / 0.5 | PASS (limit 100 ms with 2 CPUs, 500 ms with 1; with 1 CPU, 153 of 531 samples exceeded 100 ms) |
| VL-3 attempts (s) | 14.4 14.9 17.1 | 9.6 9.3 9.2 | 12.5 12.5 10.8 | 10.8 9.7 10.0 | recorded |
| VL-4 5 refusals logged, right hash | ok | ok | ok | ok | PASS |
| VL-5 two at once + 100 `true` | ok | ok | ok | ok | PASS |
| VL-6 `vexec-test.sh`, `cells-test.sh` | all passed | all passed | all passed | all passed | PASS |

The baseline fails VL-3 as the plan expected. The trial's hash is faster per attempt with 2 CPUs (about 12 s against 14 to 17 s) and a little slower with 1 CPU (about 10 s against 9.3 s). This is one run per configuration, under QEMU, on a shared host.

## Rubric
- **Security**: unchanged. The vnode stays locked across the whole file, so the file cannot change between pieces; the hash state is on the stack. VL-4, VL-5 and VL-6 show the same refusals with the same hashes. The lock is given up only at a point where a sleeping read already gives it up.
- **Soundness**: the design depends on the convention, which 8.0 does not assert, that the buffer cache and FFS read path need the kernel lock. The trial keeps the lock for the reads and releases it only around pure computation, so it does not depend on that convention changing. Only one run per configuration.
- **Fitness**: a small change in one function (`vexec_hash_chunk()`). It removes stalls of 9.5 to 17 s seen by unrelated system calls. Not tested: real hardware, or a listed file at the 1 GiB limit.
