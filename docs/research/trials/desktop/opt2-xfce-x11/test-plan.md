# Test plan: the desktop, option 2, X11 with Xfce, as a host class

Trial `desk-xfce`, branch `trial/desk-xfce`, made from the alpha commit `d48e75f`. Written on 2026-12-03 before the implementation. The common suite W1 to W9 is shared with the other two desktop trials (labwc on Wayland; GNOME or KDE); D1 to D7 are this trial's own.

## 1. The option, in the audit's words

Third audit, section 6.3 ("The desktop"):

> **X11 with Xfce.** For: the most mature desktop on OpenBSD, and VT switching works. Against: any X client can read every other client's keystrokes and screen, so an agent with a window could watch the person.

Section 6.2 puts it among the optional profiles: "Xfce on X11 as a fallback desktop". Section 6.1 states the constraint it runs into:

> With load-time verification enforced, the host runs only files in the release's signed list. Decision BS makes package entries valid only inside a cell, and a cell has no display. [...] Pre-installing them needs two things:
> - a host class of packages, listed in the release manifest;
> - a revised decision G.

Section 6.7 adds: "The kernel's list holds at most 65,536 lines; a desktop set must fit in it." R3 option 2 ("The desktop in tier 1 now") names the price: "the desktop's whole package set has to be listed, signed and updated before anything ships."

## 2. What the option must achieve here

1. An Xfce session for an ordinary user, on Xorg, on the alpha image with load-time verification in `enforce` and the securelevel at 2, every program it runs being listed in the signed verification list and immutable: the "host class".
2. The host class built by scripts from verified inputs only, reproducible by a person from scratch.
3. Its costs measured (W7).
4. The audit's claim against X11 tested, not assumed (W5).

## 3. Environment

- Host: 16 processors, no hardware virtualization, QEMU 10.0.13 under TCG. Every guest under `vmslot`.
- Image: the trial's copy-on-write layer over the alpha image (OpenBSD 8.0 amd64 with the prototype kernel, Secure Boot with test keys, root on a softraid CRYPTO volume). Measured before any change (run `explore1`, 2026-12-03): `kern.securelevel=2`, `mode=enforce hashes=798 refused=0`, 919 lines in `/etc/pukara/vexec.manifest`; `/usr/X11R6` 641M and `/usr/local` 2.3G free (`/usr/local` mounted `wxallowed`); `/tmp`, `/home` and `/var` mounted `noexec`; `machdep.allowaperture=0`; no X sets, no packages, no user other than root.
- Display: the efifb console. With QEMU's `-vga std` the loader picks 2048x2048, because OpenBSD's EFI loader takes the GOP mode with the most pixels (`efiboot.c`, `efi_makebootargs`) and OVMF offers every mode that fits the 16 MiB of video memory. The desktop runs use `-device VGA,vgamem_mb=4`, where the largest mode that fits is 1280x800, through a subclass of the harness's display guest. USB tablet and keyboard (harness), QMP for keys and screenshots.
- Guests: 2 processors and 3G for maintenance runs; 4 processors and 4G (the slot's maximum) for desktop runs.
- Inputs: the X sets `xbase80`, `xfont80`, `xserv80`, `xshare80` (checked with `signify -C` against the 8.0 `SHA256.sig`); the package closure of `xfce`, `firefox-esr` and `xfce4-terminal` from `scripts/alpha/fetch-packages.py`, verified against the signed 8.0 package list; `xfce-extras` measured only (D7).
- Keys: the trial's copy of the test release key, which signed the image's list.

## 4. The implementation to be tested (planned)

- `scripts/alpha/fetch-release.sh xsets`: a new mode fetching the four X sets, verified and locked like the base sets.
- `scripts/alpha/desktop-hostclass.py` with the guest jobs it runs:
  - `inputs`: verify the X sets and the packages; read every member of every input, with its installed path, mode, hash and ELF header;
  - `install`: one maintenance boot (single-user, persistent): extract the X sets and `/var/sysmerge/xetc.tgz` as the installer would, `pkg_add` from a read-only package disk (pkg_add checks each package's signature again), add the desktop user; walk the FFS file systems before and after, and write every new file the list rules select (any execute bit, or an ELF program or shared object) with its hash;
  - `list`: on the host, accept a new entry only if its hash is one the verified inputs hold for that path (D1), merge with the image's list, sort, check the format and the count, sign with the test key;
  - `flag`: a second maintenance boot: install the list and its signature, `chflags schg` every listed file, run `check-immutable.sh`.
- Session start: `startx` by the user after logging in on `ttyC0`, with `~/.xinitrc` running `dbus-launch` and `startxfce4`, as the package readmes say. `/etc/fbtab` gives the console's devices to whoever logs in on `ttyC0`, and `Xorg` is not set-user-ID in 8.0. `xenodm` is not used: it adds a root daemon and a greeter running at every boot, and its scripts in `/etc/X11/xenodm`; `startx` keeps the daemon set unchanged.

## 5. Test cases

Each result is PASS, FAIL, BLOCKED (with the reason) or NOT RUN. A refusal is judged by its outcome (errno, the kernel's `vexec:` line, the refusal counter), not by a tool's exit status. Claims about PukaraBSD's rules are tested as root.

### W1. Inputs
- Steps: verify the X sets with `signify -C`; run `fetch-packages.py xfce firefox-esr xfce4-terminal` with the trial's `PUKARA_BUILD`; record package counts, compressed and installed sizes, files per input.
- Pass: every input verifies; counts and sizes recorded.

### W2. Install as a host class (maintenance time, `--single-user --persist`)
- W2a: the X sets and `xetc.tgz` extract without error.
- W2b: `pkg_add` installs the closure from the package disk with signatures checked, without `-D unsigned`; `pkg_info` lists the three packages wanted.
- W2c: the new files the list rules select are listed, with hashes.
- W2d: the merged list has exactly the spec's format (each line `SHA256 (PATH) = HEX`, 64 lowercase hex digits, LF, no blank line, sorted by path in code-point order, each path once), keeps every line of the original list unchanged, holds at most 65,536 lines, and verifies with `signify -V` under the image's public key.
- W2e: after the flag boot, `check-immutable.sh` reports every listed file immutable.
- W2f: `df` before and after; nothing is moved off the image's layout unless a file system is too small, and then the change is stated.
- Pass: all six hold.

### W3. The desktop starts under enforce at securelevel 2
- Steps: boot the image multi-user with the display; on the serial console check `kern.securelevel=2` and `mode=enforce`; log in as the user on `ttyC0` by QMP keys; run `startx`; wait for `xfce4-panel` and `xfdesktop`; screenshot.
- Pass: `Xorg` runs with the `wsfb` driver (its log says so), the Xfce panel and desktop are visible in the screenshot, and the securelevel and mode are unchanged afterwards.

### W4. A terminal, and Firefox ESR rendering a local page
- Steps: open `xfce4-terminal`; open `firefox-esr` on a local HTML page under `~/Downloads` (the package's unveil allows it); screenshot each.
- Pass: both windows render, the page's text is readable in the screenshot.

### W5. Isolation attacks: a second X client as the same user
- W5a, keystrokes: a client started as the same user (from the serial console, `DISPLAY=:0` with the user's `XAUTHORITY`) records input while text is typed by QMP `send-key` into the terminal, and into a password field in Firefox. Two methods from xbase: `xinput test-xi2 --root` (XInput 2 raw events) and `xev -id WINDOW -event keyboard` (events on the victim's window).
- W5b, screen: the same client runs `xwd -root`; the image is converted on the host and compared with the QMP screenshot.
- Controls: positive, the typed text is visible in the victim's window (QMP screenshot), so the input really went to the victim; negative, a client of another user without the cookie fails to connect, so the boundary is the cookie, which every process of the user can read.
- Result: "attack succeeds" or "attack fails", each with the captured text or image as evidence.

### W6. Switch to a text console and back
- Steps: QMP `ctrl-alt-f1`; screenshot; QMP `ctrl-alt-f5` (X's console, `ttyC4`); screenshot.
- Pass: the first shows the text console, the second the desktop again, and X still answers (`xdpyinfo`).

### W7. Costs
- Files and hashes added to the list (lines, distinct hashes), against the limit of 65,536.
- Programs marked `WXNEEDED` (`PT_OPENBSD_WXNEEDED` program header) and the file system each needs.
- New set-user-ID and set-group-ID files.
- New listening sockets (TCP, UDP, and UNIX domain) and daemons, with the desktop running.
- Disk used per file system.
- Boot time: power-on to `login:`, and `startx` to the panel visible.
- Idle memory with the desktop up, and with Firefox open.

### W8. The image's gates
- Steps: after the install, as root in multi-user mode, run every `/usr/pukara/libexec/check-*.sh`.
- Result: each gate's output; every failure explained.

### W9. vexec refusals while the desktop runs
- Steps: before and after W3 to W6, `pukara-kctl vexec-status` and the kernel's `vexec:` lines (`dmesg`, `/var/log/messages`).
- Pass: every refusal explained; a refusal of a file the desktop needs is a FAIL of the host class.

### D1. Provenance of every new entry
- Steps: for every entry the guest reports, the host looks up the hash the verified inputs hold for that path: the content of the X set member (or of `xetc.tgz` inside `xbase80.tgz`), or the package's `@sha`, which pkg_add checks against the signed package.
- Pass: every added entry is derivable; any that is not is left out of the list and reported (a file made at install time). Positive control: a file planted in `/usr/local/bin` before the walk is reported as not derivable.

### D2. Only listed content runs (root, securelevel 2, enforce)
- D2a: a copy of `/usr/local/bin/xfce4-terminal` with one byte appended, flagged `schg`, run as root: refused with `EPERM`, a `vexec: refused exec ... not listed` line, and the counter up by one. Positive control: an exact copy, flagged `schg`, runs (rule 11).
- D2b: root writes to a listed host-class file (`/usr/local/bin/xfce4-terminal`): `EPERM`. Positive control: root writes an unlisted data file on the same file system.
- Pass: both refusals by outcome, both controls succeed.

### D3. The list itself
- D3a: running the list step twice from the same inputs gives byte-identical lists and signatures.
- D3b: after boot, `vexec-status` reports as many hashes as the merged list has distinct hashes.
- Pass: both hold.

### D4. `wxallowed`
- D4a (static): every ELF file of the inputs with `PT_OPENBSD_WXNEEDED`, and its file system.
- D4b (dynamic): the desktop, the terminal and Firefox started with `/usr/local` mounted without `wxallowed` (the fstab changed in maintenance mode).
- Pass: D4b works if D4a finds nothing on `/usr/local`; then R11's "keep `wxallowed` off every file system the host runs from" holds for this class.

### D5. The X SECURITY extension
- Steps: if the server has the SECURITY extension (`xdpyinfo -queryExtensions`), repeat W5a and W5b with a client using an untrusted cookie (`xauth generate :0 . untrusted`).
- Result: what the untrusted client can and cannot read. BLOCKED if the extension is absent.

### D6. Interpreted code outside the list (measurement)
- Count the files the host class adds that are code read by an interpreter and therefore outside the check: scripts without an execute bit, Python and Perl modules, JavaScript inside Firefox's `omni.ja`; and the interpreters the class adds.

### D7. Headroom: `xfce-extras` (measurement)
- Fetch the closure of `xfce-extras`, count what the list rules would select, without installing.

## 6. Positive controls, summarised
- W5: the victim window shows the typed text; another user's client is refused.
- D1: a planted file is caught.
- D2a: an exact copy runs; D2b: an unlisted file on the same file system can be written.
- W9: a refusal count taken before the desktop starts, so a rise is seen.

## 7. What cannot be tested here
- Real graphics hardware (`inteldrm`, `amdgpu`, their firmware), laptops, suspend and hibernation, sound, cameras, Wi-Fi: QEMU offers only a framebuffer, no sound device and no network device. BLOCKED.
- Hardware speed: boot and start-up times are measured under TCG emulation and are not those of real machines.
- Updating the host class (R4): a new package version needs a new list and a reboot; only described.
- The boot loader measuring the list (no TPM): out of scope.
- Firefox on the network: guests have no network device; only local pages.
