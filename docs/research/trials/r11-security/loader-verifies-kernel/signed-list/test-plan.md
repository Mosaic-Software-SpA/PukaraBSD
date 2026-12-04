# Test plan: R11, the loader verifies the kernel. Option B: a signed kernel list read by the loader

Trial `r11l-signed-list`, branch `trial/r11l-signed-list`, made from the alpha commit `d48e75f`. Written before the implementation. Nothing here decides anything; the decision belongs to the maintainer.

## The option, in the audit's words
Third audit, section 5, R11, first item: "list and flag `/bsd` and `/bsd.base`, and have the loader verify the kernel". Section 1.3: "Plan 14: the `boot>` prompt and the fallback `/bsd.base` start without verification." Plan 14, stage 4: "the bootloader verifies the kernel's signature ... and refuses anything else."

The brief's Option B: "The loader carries only a public key (signify Ed25519, or a justified alternative). It verifies a signed list of kernel hashes on the root file system and refuses any kernel not in it." To weigh: the extra loader code against the freedom to update kernels without a new signed loader.

The listing and flagging of `/bsd` and `/bsd.base` (an image change) is another trial's work; this one is the loader. Option A (hashes compiled into the loader) is the trial `r11l-hash-in-loader`; both use the same test IDs.

## Design to be tested
- Key: a dedicated signify Ed25519 test key for kernel lists (`pukara-test-kernels`), made for this trial with `signify -G`; only its public key and key number go into the loader. Not the release key: that key also signs `SHA256.sig` lists of every release file and the vexec manifest, and a loader that accepted any message signed by it would accept those as kernel lists.
- List: `/etc/pukara/kernels.sig` on the device the kernel is read from, in signify's embedded format (`signify -S -e`): an untrusted comment line, the base64 signature line, then the message. The message starts with the purpose line `PukaraBSD kernel list v1`, then `sequence N`, then one `SHA256 (name) = hex` line per kernel (the format of `sha256(1)` and of `SHA256.sig`).
- The loader reads the list whole (at most 4 KB), checks the key number and the signature over the message (Ed25519 from `usr.bin/signify`, SHA-512 from libsa's `sha2.c`), the purpose line, and that `sequence` is not below a floor compiled into the loader (anti-rollback for old lists). It then looks up the kernel's SHA-256, taken over the copy read once into memory, as in option A: the bytes that run are the bytes that were hashed.
- A list that is missing, unsigned, signed by another key, changed, below the floor or malformed refuses every kernel on that device. A refusal stops at `boot>` with the timeout off, as in option A.

## What it must achieve
1. The loader starts only a kernel whose SHA-256 is in a list that verifies under the compiled-in key, has the purpose line, and is at or above the sequence floor.
2. Every way of choosing a kernel goes through the check (as option A): the default, `/etc/boot.conf`, `boot>` with a path or device prefix, `set image`, `set device`, a raw partition, `/bsd.upgrade`, `/bsd.booted`.
3. The bytes that run are the bytes that were hashed (single read into memory).
4. The key and the floor are covered by the loader's Secure Boot signature.
5. A new kernel needs only a new signed list, not a new loader (the option's advantage, to be shown).
6. A refusal fails closed and says why on the console; no automatic fallback.

## Environment
As option A: TCG, OVMF with Secure Boot and the image's test keys; the trial's layer over the alpha image; the loader built in the builder guest and signed with the trial's test `db.key`; installed at maintenance time into `\EFI\BOOT\BOOTX64.EFI` and `/usr/mdec/BOOTX64.EFI`; the list installed at the same time as `/etc/pukara/kernels.sig`. Test layers keep tampered files out of the trial image. Test keys only.

## Test cases
Same IDs as option A; a refusal is judged by the console, never by an exit status.

**K1. Listed kernels boot.** K1a: the countdown boots `/bsd` (verified as `bsd.mp` from the list), to `login:`. K1b: `boot /bsd.base` (verified as `bsd`), to `login:`. K1c: `boot /bsd.rd` (verified as `bsd.rd`), the installer asks.

**K2. A tampered `/bsd` is refused.** `/bsd` replaced in single-user mode by `bsd.mp` with one byte of the copyright string changed. K2-control: the old loader boots it (`1983` on the console). K2: refused with its hash, no kernel banner, `boot>` with the timeout off, nothing boots within 3 minutes. K2b: `boot /bsd.base` then works. The fallback choice is the same as option A's and is justified there.

**K3. An unlisted kernel typed at `boot>` is refused.** `/bsd.openbsd` (OpenBSD's own genuine `bsd.rd`) and `/bsd.evil` (the tampered kernel): each refused. K3-control: the old loader boots `/bsd.openbsd`.

Own, about the list itself (each on its own test layer, each followed by `boot /bsd` refused and nothing booting):
- K3a: the list's message changed by one byte (a hash line altered), signature line kept: refused, "bad signature".
- K3b: a list signed by another Ed25519 key (a second test key) that lists `bsd.evil`: refused, "not signed with the kernel list key".
- K3c: a list signed by the right key but with `sequence` below the floor, listing `bsd.evil`: refused, "older than this loader accepts".
- K3d: no list at all: every kernel refused, `boot>` stays.
- K3e: a list signed by the right key without the purpose line (for example a signed `SHA256` file of the release format): refused.

**K4. The refusal cannot be bypassed from `boot>` or `/etc/boot.conf`.** As option A: K4a `set image`, K4b `set device`, K4c `sr0a:` prefix, K4d `esp:/evil.bsd` (and, own, a validly signed list copied to the ESP beside it does not list it), K4e `boot sr0b:` (raw), K4f `/bsd.upgrade`, K4g `/etc/boot.conf`, K4h `stty`, `machine`, `set howto`, `set timeout`, `set tty` then still refused. Controls with the old loader as in option A. K4x (finding): `boot -d` and `set db_console on` with a listed kernel, as in option A.

**K5. Secure Boot still refuses an unsigned or changed loader.** K5a unsigned: refused. K5b signed, then one byte of the compiled-in public key changed (an attacker substituting a key): refused. K5c signed: reaches `boot>`. K5d/K5e: the alpha's old signed loader accepted, then refused with its Authenticode hash in `dbx` (the rollback gap, as in option A).

**K6. Costs.**
- lines of C added to the loader: the trial's own code, and the Ed25519 code taken from `usr.bin/signify`, counted apart;
- loader size, unsigned and signed, against the alpha's 153,088 and 155,136 bytes and against option A's loader;
- boot delay: `booting` to kernel entry, three boots each, new loader against old, with the list read and signature check timed separately;
- steps per kernel update, counted from the scripts. Own, K6u: a new kernel (here `bsd.evil`, standing in for a rebuilt kernel) is added by signing a new list with a higher sequence and installing it; the same signed loader then boots it. Pass: it boots with no change to the loader. This shows the advantage and also its risk: whoever holds the list key decides what boots.

**Own tests.** K7 repeatable build (two trees, same `BOOTX64.EFI`); K9 loaded bytes from the verified copy (as option A).

## What cannot be tested here
As option A: other firmware (BLOCKED, no hardware); a device that answers a second read differently (by K9 and reading the code); hibernation resume (BLOCKED, `vioblk` has no hibernate I/O); `boot -a`. In addition: an NV-variable floor that the loader raises itself (a "ratchet", as shim's MokList and Windows' SVN do) is described, not built.
