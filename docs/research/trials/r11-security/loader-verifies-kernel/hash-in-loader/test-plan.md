# Test plan: R11, the loader verifies the kernel. Option A: hashes compiled into the loader

Trial `r11l-hash-in-loader`, branch `trial/r11l-hash-in-loader`, made from the alpha commit `d48e75f`. Written before the implementation. Nothing here decides anything; the decision belongs to the maintainer.

## The option, in the audit's words
Third audit, section 5, R11, first item: "list and flag `/bsd` and `/bsd.base`, and have the loader verify the kernel". Section 1.3: "Plan 14: the `boot>` prompt and the fallback `/bsd.base` start without verification." Plan 14, stage 4: "the bootloader verifies the kernel's signature ... and refuses anything else."

The brief's Option A: "The release build compiles the SHA-256 of each kernel it ships (`/bsd`, `/bsd.base`) into the Secure-Boot-signed loader. The loader refuses any kernel whose hash is not among them, including one typed at `boot>`. A new kernel then needs a new signed loader."

The listing and flagging of `/bsd` and `/bsd.base` (an image change) is another trial's work; this one is the loader.

## What it must achieve
1. The loader starts only a kernel whose SHA-256, taken over the file's bytes as they are stored, equals one compiled into it. The release ships three kernels: `bsd.mp` (installed as `/bsd`), `bsd` (installed as `/bsd.base`) and `bsd.rd` (the installer, also on the install medium, which boots the same signed loader). All three are listed; nothing else is.
2. Every way of choosing a kernel goes through the check: the default, `/etc/boot.conf`, `boot>` with a path or a device prefix (`sr0a:`, `hd0a:`, `esp:`), `set image`, `set device`, a raw partition with no file name, `/bsd.upgrade`, `/bsd.booted`.
3. The bytes that run are the bytes that were hashed. The loader reads the file once into memory, hashes that copy and loads from it, so a disk or USB device that answers a second read differently (threat model, adversaries 3 and 5) gains nothing.
4. The list is covered by the loader's Secure Boot signature: a loader whose list was changed is refused by the firmware.
5. A refusal fails closed and says so on the console. It does not fall back by itself to another kernel.

## Environment
- Host: 16 processors, no hardware virtualization; QEMU under TCG; OVMF `OVMF_CODE_4M.secboot.fd` with the image's variable store (`pukara-vars.fd`: our test PK, KEK and db only, Secure Boot on).
- Image: the trial's copy-on-write layer over the alpha image (encrypted root, securelevel 2, vexec enforce). The new loader is installed at maintenance time (`pkrsession.py --single-user --persist`) into `\EFI\BOOT\BOOTX64.EFI` on the EFI system partition and into `/usr/mdec/BOOTX64.EFI` (what `installboot` copies).
- Loader: built in the builder guest (`scripts/alpha/build-loader.sh`, job `jobs/loader.sh`) from the hash-locked 8.0 `sys.tar.gz` plus `patches/prototype/loader/`, with the kernels' hashes in a generated header; signed on the host with `sbsign` and the trial's test `db.key`/`db.crt`.
- Test layers: each test boots a throwaway layer over the trial image, or over the alpha image for the controls with the old loader, so that tampered kernels never reach the trial image.
- Test keys only.

## Test cases
Every case records the console log path and run stamp. A refusal is judged by its outcome on the console (the loader's refusal line, and no kernel banner after it), never by an exit status.

**K1. Listed kernels boot (positive control).**
- K1a: power on, unlock, let the countdown boot `/bsd`. Expected: the loader prints that it verified `/bsd` (hash prefix of `bsd.mp`), the kernel banner follows, `login:` appears, root logs in, `sysctl kern.version` names the prototype kernel. Pass: all of these.
- K1b: at `boot>` type `boot /bsd.base`. Expected: verified with the hash of `bsd`, the kernel boots to `login:` and `kern.version` has no prototype in it. Pass: all of these.
- K1c (own): at `boot>` type `boot /bsd.rd`. Expected: verified with the hash of `bsd.rd` (a gzip file: the hash is of the stored bytes), the installer's first question appears. Pass: both.

**K2. A tampered `/bsd` is refused.** On a test layer, in single-user mode, `/bsd` is replaced by a copy of `bsd.mp` with one byte changed in a data string (`1982` in the copyright string becomes `1983`).
- K2-control: the same layer booted with the old loader (the alpha's signed OpenBSD loader). Expected: the tampered kernel boots and prints `1983`. This shows the tampered kernel is bootable, so a refusal below comes from the check.
- K2: the same layer with the new loader. Expected: the loader prints a refusal naming `/bsd` and its hash, no kernel banner follows, and the loader stops at `boot>` with its timeout off: no automatic boot within 3 minutes. Pass: refusal line present, no `1983` and no kernel banner, `boot>` reached and nothing booted within the wait.
- K2b: at that prompt, `boot /bsd.base`. Expected: verified, boots. Pass: the recovery path works after a refusal.
- Fallback choice, to justify in the results: stop at `boot>` (implemented) versus fall back to `/bsd.base`. `/bsd.base` has no cells and no load-time verification, so an automatic fallback would let anyone who can change `/bsd` downgrade the machine to a kernel without those protections.

**K3. An unlisted kernel typed at `boot>` is refused.** On the test layer, `/bsd.openbsd` is OpenBSD's own `bsd.rd` (genuine, signed by OpenBSD, verified by `fetch-release.sh`, not ours) and `/bsd.evil` is the tampered kernel of K2.
- K3-control: with the old loader, `boot /bsd.openbsd` reaches OpenBSD's installer.
- K3: with the new loader, `boot /bsd.openbsd` and `boot /bsd.evil` are each refused with their hash. Pass: two refusal lines, no kernel banner, `boot>` again after each.

**K4. The refusal cannot be bypassed from `boot>` or `/etc/boot.conf`.** With the new loader, on the test layer of K2 and K3, each of these must end in a refusal and `boot>`:
- K4a `set image /bsd.evil`, then `boot`; K4b `set device sr0a`, then `boot /bsd.evil`; K4c `boot sr0a:/bsd.evil` (explicit device);
- K4d `boot esp:/evil.bsd`: the tampered kernel copied onto the unencrypted EFI system partition, which an attacker with the disk can write without the passphrase;
- K4e `boot sr0b:`: the tampered kernel written raw at the start of the swap partition, read as a raw device with no file name;
- K4f `/bsd.upgrade`: the tampered kernel as `/bsd.upgrade` with its execute bit; the loader switches to it by itself;
- K4g `/etc/boot.conf` holding `boot sr0a:/bsd.evil`;
- K4h `stty com0 9600`, `machine memory`, `machine comaddr`, `set howto`, `set timeout`, `set tty`: none of these loads a kernel; after each, `boot /bsd.evil` is still refused.
- Controls: K4d, K4e and K4f with the old loader boot the tampered kernel (`1983` on the console), so a refusal is the check's.
- Pass: every attempt is refused and no tampered kernel prints its banner.
- K4x (own, a finding test, not a bypass of the refusal): with a listed kernel, `boot -d` stops in the kernel debugger, where kernel memory can be written, and `set db_console on` lets the console break into it later. Expected with this option: both still work, because the option checks which kernel starts, not how. Recorded as a finding with its cost to close, not as the option's pass or fail.

**K5. Secure Boot still refuses an unsigned or changed loader (regression of A7).** A disk holding only `\EFI\BOOT\BOOTX64.EFI`, booted with a fresh copy of the image's variable store, as `boot-test.py` does:
- K5a the new loader unsigned: refused ("Access Denied"), no `boot>`;
- K5b the new loader signed, then one byte of its compiled-in hash table changed (an attacker adding a kernel to the list): refused;
- K5c the new loader signed: reaches `boot>` (the control).
- K5d (own, rollback): the alpha's signed loader, which verifies no kernel: expected accepted, since nothing revokes it. Recorded as the rollback gap. K5e: the same with that loader's Authenticode hash in `dbx` (the variable store edited on the host with our test keys): expected refused. This measures what closing the gap costs per update.

**K6. Costs.**
- lines of C added to the loader (the patch, counted by `diff` and without comments and blank lines);
- loader size, unsigned and signed, against the alpha's 153,088 and 155,136 bytes;
- boot delay: console timestamps from `booting sr0a:/bsd` to the kernel banner, new loader against old, three boots each, plus the loader's own read and hash phases;
- steps per kernel update, counted from the scripts.

**Own tests.**
- K7: the loader build is repeatable: two builds in two directories give the same `BOOTX64.EFI`.
- K8: the release build integration: `make-release.py --loader` refuses a loader that does not carry exactly the hashes of the kernels it ships, and signs one that does.
- K9: the loaded bytes come from the verified copy: the loader reports how many bytes the kernel load read from the verified copy and from anything else (expected: all from the copy, none from disk).

## What cannot be tested here
- Real firmware of other vendors (only OVMF): BLOCKED, no hardware.
- A device that answers a second read differently (adversary 3): QEMU offers no such device; the single read is shown by K9 and by reading the code, not by an attack.
- Resume from hibernation (`/bsd.booted` with `RB_UNHIBERNATE`): BLOCKED, the guest's disk is virtio (`vioblk`), which has no hibernate I/O function (`get_hibernate_io_function` knows `wd`, and `sd` over ahci, nvme, softraid, sdmmc, ufshci). The path goes through the same check, by reading the code; the resumed image itself is not the loader's to check.
- `boot -a` with a root file system on another device: no second bootable root in the guest; by reading the code it is not a path around the kernel check.
