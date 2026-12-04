# Trial r11-fail-closed: test plan

Written on 2026-12-03, before the implementation, on branch `trial/r11-fail-closed` made from the alpha commit `d48e75f`.

## The item, in the audit's words
Third audit, section 5, R11: "load the list early and fail closed". Section 4.2: "No plan says who loads the list, when, or what a failure does. The alpha loads it late and fails open." The alternative is the alpha as it is: the baseline.

Today `/etc/rc.securelevel` loads the list late (after the network, `syslogd`, `ntpd` and the other early daemons) and, on any failure, prints a line such as "THE VERIFICATION LIST DOES NOT VERIFY; NOTHING IS ENFORCED" while the boot goes on to multi-user with the table open to any root process (`docs/specs/load-time-verification-list.md`, "Errors and what happens").

## What it must achieve
1. No failure of the load reaches multi-user: every failure stops the boot before the network and before any daemon.
2. "Early" means that nothing unchecked can run before the table closes and decide what goes into it.
3. Root at securelevel 2 cannot arrange, for the next boot, that the list is not loaded (the decision files cannot be changed).
4. The good path still boots to `enforce` at securelevel 2, and the boot test still passes.

## Design to be tested
### Where "early" can be on OpenBSD 8.0
From `/etc/rc` of 8.0 (`build/work/usrc/etc/rc`):
| Point | What has run before it | Cost |
|---|---|---|
| E0: the boot loader or the kernel, before `init` | the loader only | loader or kernel code (spec, open question 2, options 1 and 2); another track's work |
| E1: `init`, before `/etc/rc` | `init` | a C change to `init`; still reads the key from disk (option 3) |
| E2: top of `/etc/rc`, before `fsck` and the mounts | `init`, `sh`, `rc.subr`, `rc.conf` parsing | `signify` and `pukara-kctl` live on `/usr`, which is not mounted yet |
| **E3: right after the mounts (`mount -uw /`)** | the above, `swapctl`, `fsck -p`, `mount -a -t nonfs,vnd` | nothing to move: every tool is mounted |
| E4 (alpha): `rc.securelevel` | the above and `netstart`, `syslogd`, `ntpd`, `slaacd`, `dhcpleased`, `resolvd`, `unwind`, `pflogd`, RPC daemons, `savecore`, `kvm_mkdb` | none |

Chosen: **E3**. Everything that runs before it is a static program from `/sbin` or `/bin` (to be checked, FC-12), on the list and immutable, driven by files that this trial makes immutable. E2 would check `fsck` and `mount` too, but only by moving the verifier to the root file system; against root at securelevel 2 (who cannot change those immutable programs) it adds nothing.

Two findings shape E3:
- `pukara-kctl` and `signify` are dynamically linked (`readelf -l`: `INTERP /usr/libexec/ld.so`); `/bin` and `/sbin` are static. A dynamic program run before the table closes takes its libraries from `/usr/lib` and from `/var/run/ld.so.hints`, both writable by root at securelevel 2 (a new file in `/usr/lib`, or the hints file of the last boot, which `/etc/rc` removes only later). So at E3 the loader runs **only static code until the table is closed**: `pukara-kctl` is linked statically (`-static -pie`), the table is filled and closed first, and the signature is checked right after, by `signify` under enforcement (a planted library is then refused). A list that does not verify still stops the boot; it is only checked a moment later.
- `savecore` and `acpidump` read kernel memory, which only securelevel 0 allows (`kern.allowkmem=0`). To close the window in which config-driven steps run at securelevel 0 (a `!` line of a `hostname.if` file, a `|` action of `syslog.conf`, `netstart` itself: any of them could clear a flag at level 0), `/etc/rc` raises the securelevel to 1 right after the load, and runs `savecore` and `acpidump` between the load and that rise. `rc.securelevel` still raises it to 2 before the network daemons, as in the alpha (pf rules change after E3, which level 2 forbids).

### What "closed" does
| Option | For | Against |
|---|---|---|
| halt | nothing runs at all | no repair in place: the person must know to type `boot -s`; looks like a dead machine |
| **single-user: `/etc/rc` exits 1, `init` starts the single-user shell** | OpenBSD's own path for a boot that cannot go on (a failed `fsck` does the same); no network, no daemon, no `getty`; the person at the console gets the maintenance state the alpha already uses for repair (securelevel 0, flags can be cleared); leaving the shell re-runs `/etc/rc`, which stops again, so multi-user is never reached while the fault lasts | the console gets a root shell without a password while `/etc/ttys` marks it `secure` (as `boot -s` already does) |
| a maintenance shell of our own that never returns | the same | adds code for nothing `init` does not already do |

Chosen: **single-user**.

### Failures that stop the boot (all of them)
`/etc/pukara/rc.vexec` missing; `pukara-kctl` missing or not executable; a kernel without `kern.pukara` (`bsd.base` or a stock kernel); a table that is not empty and open before the load; `vexec.mode` other than `enforce` or `report`; `vexec-add` failing (malformed line, more than 65,536 lines, a batch the kernel refuses); `vexec-mode` failing; the signature failing; after the load, a status other than the wanted mode with exactly the number of different hashes of the list; the securelevel not rising to 1.

`bsd.base` therefore always stops in single-user: it remains the kernel to repair from, but it can no longer be a way to run the system without verification (root at securelevel 2 can name it in `/etc/boot.conf`, FC-6).

### Decision files made immutable
The files read before the table closes, and the one that raises the securelevel to 2: `/etc/rc`, `/etc/rc.d/rc.subr`, `/etc/rc.conf`, `/etc/rc.conf.local`, `/etc/fstab`, `/etc/rc.securelevel`, `/etc/pukara/rc.vexec`, the list, its signature, `vexec.mode`, the public key, and the file that lists them (`/etc/pukara/boot.files`). `install.site` sets `schg` on them last; `check-immutable.sh` checks them.

## Environment
- Host: 16 processors, no hardware virtualization; QEMU TCG under `vmslot`; guests with 2 processors and 3G (pkrsession defaults), the boot test with its own 4 and 4G.
- Baseline: the alpha image `pukara.qcow2` (release `SHA256.sig` `37f35fda…`), on throwaway layers of this trial before its image is rebuilt.
- New: this trial's release (`make-release.py` from the alpha's kernels and ramdisk, with a static `pukara-kctl`) and image (`make-image.py all`), rebuilt, not edited in single-user mode: the change is in `/etc/rc`, `install.site` and the site set, which only a fresh install exercises.
- Lists for the failure cases are made on the host from the release's own list and signed with the trial's copy of the TEST key; they reach the guest on the `--in` disk.

## Test cases
Each failure case is run on the baseline and on the new image. "Stops" means: the console shows the `pukara:` reason and the stop message, the boot reaches "Enter pathname of shell or RETURN for sh:", and never `login:`. For the baseline, the expected (alpha) behaviour is recorded with evidence that an unlisted program runs (a changed copy of `/bin/echo` on `/usr`).

| ID | Case | Steps | New: pass if | Baseline: record |
|---|---|---|---|---|
| FC-0 | Positive control: the good list | normal boot | `login:`; `vexec-status` says `mode=enforce hashes=D` with D the number of different hashes of the list; securelevel 2; the console shows the load and securelevel 1 before `starting network` | mode, count, where the load comes in the console |
| FC-1 | Corrupted list signature | one byte of the Base64 in `vexec.manifest.sig` changed | stops, reason "does not verify" | |
| FC-2 | Malformed list line | one hash written in upper case, list re-signed with the test key (signature valid) | stops, reason from `vexec-add` ("bad hash") ; mode off, 0 hashes | |
| FC-3 | Missing `pukara-kctl` | file moved away in single-user mode | stops, reason "missing" | |
| FC-4 | Kernel refuses a batch | a line with 64 zeros placed in the second batch of 1,024; re-signed | stops, reason "the kernel refused the hashes" (`EINVAL`); mode off | count left in the table; whether a root process can then fill it and raise the mode |
| FC-5 | Kernel refuses the batch because the table was closed first ("root code that runs first") | a line added to `/etc/rc` ahead of the load that loads the real list plus one extra hash and raises the mode | stops, reason "not empty" | whether the extra hash's file runs |
| FC-6 | Kernel without verification, chosen by root at securelevel 2 | as root in multi-user: `echo 'boot /bsd.base' >/etc/boot.conf`, reboot | stops, reason "no load-time verification" | whether multi-user runs unverified |
| FC-7 | `vexec.mode` says `off` | file rewritten | stops | |
| FC-8 | Decision files at securelevel 2 | as root in multi-user: append to each decision file, `rm` it, `chflags noschg` it | every attempt fails with "Operation not permitted" and the files are unchanged (hash before and after); positive control: the same append works on an unflagged file at level 2, and on a decision file at securelevel 0 after `chflags noschg` (single-user) | which decision files root can change (expected: all) |
| FC-9 | Single-user is not a way out | in the stopped state, leave the shell | `/etc/rc` runs again and stops again; no `login:` | n/a |
| FC-10 | The stopped state | `ps -ax`, `sysctl kern.securelevel`, `pukara-kctl vexec-status` | no `syslogd`, `ntpd`, `cron`, `smtpd`, `getty`; securelevel 0 | n/a |
| FC-11 | Steps moved or added | console of FC-0; `ls -l /var/db/acpi`; `savecore` exit | no "Operation not permitted" on the console; ACPI tables written this boot | n/a |
| FC-12 | Nothing dynamic before the table closes | (a) inspection: `readelf -l` of every program `/etc/rc` runs before the load, and of the release's `pukara-kctl`; (b) run: in multi-user, a copy of `libc` with one byte appended, offered through `LD_LIBRARY_PATH` to `/usr/bin/true` | (a) all static; (b) refused (`EPERM`, a `vexec: refused mmap` line, the count rises) | (a) which dynamic programs run before the table closes |
| FC-13 | The gate | `boot-test.py` on the new image, its `base-kernel-fallback` step changed to expect the single-user stop | exit 0 | the alpha's last run |

## Positive controls
FC-0 (the good list enforces; given before and after the failure cases, so that each stop is known to come from the case and not from a broken image); in FC-8, the same write succeeding on an unflagged file at securelevel 2 and on a decision file at securelevel 0; in FC-12(b), `/usr/bin/true` running without `LD_LIBRARY_PATH`.

## What cannot be tested here, and why
- The library-planting attack against the baseline's dynamic loader tools before the table closes is not run end to end: a planted `libc` that the system would load makes every later dynamic program fail, including `login`, so the shell needed to observe it would not come up. FC-12(a) shows the exposure by inspection instead; it is reported as such.
- Real hardware, a physical console and `/etc/ttys` with an `insecure` console: not available; the single-user password is noted, not tested.
- A boot loader that verifies the kernel (another track) is not here; FC-6 only shows what `/etc/rc` does once a kernel without verification has started.
