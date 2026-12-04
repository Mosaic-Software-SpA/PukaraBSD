# Test plan: desktop option 1, Wayland with labwc

Trial `desk-labwc`, branch `trial/desk-labwc`, made from the alpha commit `d48e75f`. Written on 2026-12-03 before the guest-side implementation, after the fact-finding listed under "Facts" (one boot of the unchanged image, the signed package index, the signed 8.0 ports tree and the labwc 0.20.2 source). The common suite W1 to W9 is the one the other desktop trials (Xfce on X11; GNOME or KDE) run; X1 to X8 are this trial's own.

## The option, in the audit's words

Third audit, section 6.3:

> **Wayland with labwc (recommended).** For: clients cannot read each other's input or screens, which an agent's window must not be able to do (plans 19 and 26). It is a stacking desktop staff can use without training. Against: Wayland on OpenBSD is young. VT switching is reported missing from seatd (not verified here), and decision Q's reserved approval screen needs it. Test it on the business's laptops first.

Section 6.2, row "Default signed set, staff desktop (host class)": "labwc on Wayland, with foot, fuzzel and swaylock; Firefox ESR; zathura with mupdf for PDF; KeePassXC; wireguard-tools", "All packaged for 8.0; Firefox ESR needs no W^X exemption".

Section 6.1: "With load-time verification enforced, the host runs only files in the release's signed list. [...] Pre-installing them needs two things: a host class of packages, listed in the release manifest; a revised decision G." Section 6.7: "The kernel's list holds at most 65,536 lines; a desktop set must fit in it." R3 recommends that a staff desktop role get its own plan later; this trial informs that plan and decides nothing.

## What the option must achieve

1. A host class (X sets and desktop packages) that keeps the alpha's invariant: on the host, only a file whose hash is in the signed list and that cannot change runs or is mapped as code, at securelevel 2, with the list within the kernel's 65,536.
2. A labwc session that an ordinary user can use under `enforce`, with a terminal and a browser.
3. The audit's isolation claim, under attack: a second client cannot read another client's keystrokes or screen, or inject input.
4. A way to the text console and back (VT switching), which decision Q's reserved approval screen needs.
5. Costs one maintainer can carry: files, hashes, exemptions, set-ID files, daemons, disk, time, memory.

## Environment

- Host: 16 processors, no hardware virtualization: QEMU under TCG. Guests run under `vmslot` with at most 4 processors and 4G.
- Image: the trial's copy-on-write layer over the alpha image (OpenBSD 8.0 amd64 with the prototype kernel; encrypted root; Secure Boot with test keys; vexec `enforce`; securelevel 2; `/tmp`, `/home`, `/var` `noexec`; `/usr/local` `wxallowed`).
- Harness: `build/trials/bin/pkrsession.py` (git-ignored, shared). Its in-disk is a fixed 16 MB, so the X sets and packages go in on an extra read-only FAT32 disk, through its Python API (`Session(extra_disks=...)`).
- Signing: the trial's own test key, `build/trials/desk-labwc/build/test-keys/pukara-test-release.sec`, on the host only.

## Facts established before this plan (evidence in results.md)

- **F1, packages.** The signed 8.0 package index (13,060 packages) has labwc-0.20.2, wlroots-0.19.3v0 and 0.20.1v0, seatd-0.9.3p0, foot-1.28.0, fuzzel-1.15.0, swaylock-1.8.5, grim-1.5.0, wev-1.1.0, wayland-utils-1.2.0, xwayland-24.1.13, wl-clipboard-2.3.0, firefox-esr-153.4.0. **wtype is not packaged** (nor wlrctl or ydotool), so W5(c) needs another client that speaks the virtual-keyboard protocol. The closure of the ten packages asked for is 97 packages, 395 MB; it brings Xwayland (a run dependency of the wlroots port), havoc, swaybg, swayidle and gtk4's icon-cache tool (run dependencies of the labwc port), and Python 3.14 (libinput-openbsd, glib2, xcb-util-errors).
- **F2, display.** The image has `efifb0` (2048x2048, 32 bpp) and no `/dev/drm*`; "Bochs VGA" is "not configured". 8.0's GENERIC attaches `drm` only at inteldrm, radeondrm and amdgpu. So labwc's DRM backend must fail here.
- **F3, seatd.** The 8.0 port patches seatd's `terminal.c` for OpenBSD: VT switching through wscons' USL compatibility ioctls (`VT_GETSTATE`, `VT_SETMODE` with `VT_PROCESS`, `WSDISPLAYIO_SMODE`); the keyboard's raw mode is not set ("XXX ignore for now"); libseat is patched to fall back to the `noop` backend, "the only one working on OpenBSD for now". The 8.0 kernel implements those ioctls (`WSDISPLAY_COMPAT_USL` in GENERIC).
- **F4, labwc's protocol policy** (source, matching the signed port's distinfo). By default every privileged protocol is offered to every client (`rc.allowed_interfaces = UINT32_MAX`): screencopy, image-copy-capture, virtual keyboard and pointer, data control (clipboard), layer shell, foreign toplevel, session lock, input method, among 20. An `rc.xml` block `<privilegedInterfaces>` restricts them for ordinary clients; a client in a security context (security-context-v1) gets an allow list without any of them. Ctrl+Alt+F1..F12 are taken by labwc for `wlr_session_change_vt`, only when it has a session.

## Backends to try (each says what it proves)

- **B1, DRM** (`wlr_backend_autocreate`, with seatd): expected to fail here; the error is recorded. Proves nothing about a real laptop except that the session setup reaches the DRM probe.
- **B2, nested in Xorg** (`WLR_BACKENDS=x11`, `WLR_RENDERER=pixman`, inside Xorg on `wsfb`): visible in QMP screenshots, real keyboard and pointer through Xorg. Proves labwc and its clients run under `enforce` and that the protocol behaves; does not prove DRM, KMS, seatd or VT switching, and adds an X server that a real desktop would not have.
- **B3, headless** (`WLR_BACKENDS=headless`, `WLR_RENDERER=pixman`): no display, no input devices; screenshots by grim inside the session. Proves the protocol behaviour (W5) with no X server present; QMP shows only the console.
- **B4, headless with libinput through seatd** (`WLR_BACKENDS=headless,libinput`): a libseat session through the seatd daemon, keyboard from wscons. The only way here to exercise seatd's VT switching path (W6), without a DRM master.

## Common test suite

Every result is PASS, FAIL, BLOCKED (with the reason) or NOT RUN, with the log path and run stamp.

### W1, inputs
- Steps: use `build/trials/shared/xsets/` (verified with `signify -C` again by `make-host-class.py`); fetch the closure with `scripts/alpha/fetch-packages.py labwc seatd foot fuzzel swaylock grim wev wayland-utils wl-clipboard firefox-esr` under the trial's `PUKARA_BUILD`; record counts and sizes (archive bytes, installed bytes, files).
- Pass: every set and package verifies against its signed index; counts and sizes recorded. Fail: any file that does not verify.

### W2, install as a host class (maintenance time)
- Steps, on the host: `scripts/alpha/make-host-class.py` reads the verified sets and packages, selects files by the spec's rules (any execute bit, or an ELF program or shared object; hard links under their own name), merges them with the release list, sorts by path in code-point order, checks the 65,536 limit, signs with the trial's test key. Then in one boot with `pkrsession` `--single-user --persist`: extract the X sets as the installer does (`tar -zxphf`, then `/var/sysmerge/xetc.tgz`), `pkg_add` the ten packages from the read-only package disk (pkg_add checks each package's signature), scan every local file system before and after with the same rules, install the list and its signature in `/etc/pukara/`, `chflags schg` every newly listed file, run `check-immutable.sh`.
- Expected: the guest's scan of new selected files equals the host's added lines, hash for hash; the merged list verifies in the guest; every listed file is immutable.
- Pass: no selected file on disk is missing from the signed list, no listed file is missing or different on disk, `check-immutable.sh` passes, the list is under 65,536 lines. Any difference is reported per file (FAIL if it would make a file unrunnable or leave an unlisted runnable file).
- Watch: `/usr/local` `wxallowed` (only file system where a `WXNEEDED` program can run); `noexec` on `/tmp`, `/home`, `/var`; `XDG_RUNTIME_DIR` (must be made: no logind).

### W3, a labwc session for an ordinary user
- Steps: normal boot (vexec `enforce`, securelevel 2, checked first); as the user `desk` (made at maintenance time, group `_seatd`), start labwc with `XDG_RUNTIME_DIR=/tmp/run-desk` (mode 700) under B2 and B3; start foot; screenshots by QMP (B2) and by grim (B2 and B3).
- Expected: labwc runs, maps a foot window, and the screenshots show it; `vexec-status` shows `mode=enforce` and the refusal count before and after.
- Pass: a screenshot with labwc's decorations and a foot window, taken under `enforce` at securelevel 2. Positive control for "enforce is on": an unlisted copy of `/usr/local/bin/foot` refused with `EPERM` and a rising count in the same boot.

### W4, foot and Firefox ESR
- Steps: in the W3 session, foot runs `uname -a; sysctl kern.securelevel`; Firefox ESR (`MOZ_ENABLE_WAYLAND=1`) opens a local page `file:///home/desk/w4.html`; screenshot.
- Pass: the page's text visible in a screenshot, and Firefox's window a Wayland client (it appears in `wayland-info`'s or labwc's client list, not through Xwayland).

### W5, isolation attacks from a second client running as the same user
Victim: foot (or wev) with keyboard focus. Attacker: a second client, same user, started later, never focused. Keystrokes are typed through QMP (B2: QEMU keyboard to Xorg to labwc) or injected (B3).
- **W5a, read keystrokes.** (1) wev in its own window: positive control, it sees keys only while focused. (2) An attacker that binds `wl_keyboard` without focus: expected to see nothing. (3) What an attacker would try next: a layer-shell surface with exclusive keyboard interactivity (as fuzzel and swaylock use), an input-method grab, the clipboard through data control (`wl-paste`, copying a "password" in the victim), and the session lock. Pass for the audit's claim: none yields the victim's keystrokes or clipboard. Each outcome is recorded with the client's own output.
- **W5b, capture the screen.** `grim` from the attacker, through wlr-screencopy and ext-image-copy-capture: does labwc give screen capture to every client? Expected from F4: yes, by default. Evidence: the attacker's PNG shows the victim's window content.
- **W5c, inject input.** wtype is not packaged; `wlprobe.py` (this trial's client, pure Python over the Wayland socket) creates a virtual keyboard and types into the focused victim. Evidence: the text appears in the victim (screenshot, or wev's log).
- **W5d, security-context-v1.** `wlprobe.py` creates a restricted listening socket through `wp_security_context_manager_v1`; `wayland-info`, grim, wl-paste and the injector run through it. Pass: (b) and (c) and the clipboard read fail through the restricted socket, while the same tools succeed on the normal socket (positive control).

### W6, VT switching
- Steps: under B2 and B3, Ctrl+Alt+F2 then Ctrl+Alt+F1 through QMP; QMP screenshots before, between and after; `wsconsctl display.focus`. Under B4 (seatd running, user in `_seatd`): the same, with seatd's debug log.
- Expected: B2 and B3 have no session: BLOCKED for the real case (no DRM master here), recorded with what happens. B4 shows whether seatd's USL path switches away and back on OpenBSD.
- Separately: what seatd and labwc on OpenBSD do about VT switching, from the port's patches and README, labwc's source and a generic web search.

### W7, costs
Files and hashes added; programs marked `WXNEEDED` and their file system; new set-ID files; daemons (seatd, messagebus) and users; disk (`df`, `du`); time to the desktop (boot to labwc's first frame, labwc start to foot mapped); idle memory (`vmstat`, `ps` RSS of labwc and clients).

### W8, the image's gates
`/usr/pukara/libexec/check-*.sh` in the normal boot after W2 (and `vexec-test.sh` as a regression check). Record each failure and its cause.

### W9, vexec refusals during the session
The kernel's `vexec:` lines (`dmesg`, `/var/log/messages`) and the refusal count, before the session, after each step, at the end. Each refusal explained (which file, why unlisted or not immutable).

## This trial's own tests

- **X1, the host's list against the installed system.** Part of W2: the host-side list (from signed archives) and the guest's scan (from what pkg_add left) must agree. Anything pkg_add makes at install time (`@sample`, `@exec`, `@tag`) is shown.
- **X2, a hardened `rc.xml`.** A system `rc.xml` with `<privilegedInterfaces>` allowing only what the desktop itself needs (layer shell for fuzzel, session lock for swaylock), labwc started with `-C` on a root-owned, immutable directory. Repeat W5b, W5c and the clipboard read. Then: can a same-user client undo it (write its own `~/.config/labwc`, `labwc --reconfigure`)?
- **X3, same-user attacks below the protocol.** `ktrace -ti -p` on labwc and on the victim, as the same user: do the trace's I/O records hold the typed characters? Positive control: the victim's own display of them.
- **X4, the interpreter route.** `python3.14` is in the closure and marked `WXNEEDED`. Can a same-user Python script run native code that is on no list (ctypes, anonymous memory)? Positive control: an unlisted program file refused in the same boot.
- **X5, the class is enforced like the base.** A changed copy of a class program (`/usr/local/bin/foot`) on `/usr/local` is refused (`EPERM`, count rises); the listed original runs; a class file made writable at maintenance time and booted is refused as "not immutable".
- **X6, Xwayland.** The closure brings Xwayland, and labwc starts it for X clients. If time allows: two X clients under Xwayland, one reading the other's keystrokes (`xinput test` style through XInput2), against the same attempt between Wayland clients.
- **X7, B1.** labwc with `wlr_backend_autocreate` and seatd running: the error, recorded.
- **X8, the 65,536 limit.** The merged list's line and distinct-hash counts against the limit, and the room left for the audit's other desktop packages (zathura with mupdf, KeePassXC, wireguard-tools) computed on the host.

## Positive controls (summary)

| Negative check | Positive control |
|---|---|
| unlisted copy of a class program refused (X5, W3) | the listed original runs |
| attacker without focus sees no keys (W5a) | wev with focus sees them |
| restricted socket denies capture and injection (W5d) | the same tools work on the normal socket |
| hardened `rc.xml` denies capture (X2) | default `rc.xml` allows it (W5b) |
| python route (X4): unlisted native code | an unlisted program file is refused in the same boot |

## What cannot be tested here, and why

- **DRM/KMS, GPU acceleration, real VT switching with a DRM master, multiple monitors, suspend and hibernation:** QEMU emulates no Intel or AMD GPU (F2). Only a laptop with inteldrm or amdgpu can show them; W6's real case is BLOCKED here.
- **Real input hardware** (touchpads, Wi-Fi keyboards): QEMU's USB keyboard and tablet only.
- **Performance and latency:** TCG emulation is many times slower than hardware; times measured here are upper bounds for this host, not predictions for a laptop.
- **Audio, camera, calls:** no devices in the guest.
- **The design's early-boot list loading:** the alpha loads the list from `/etc/rc`; this trial uses the alpha's mechanism unchanged.
