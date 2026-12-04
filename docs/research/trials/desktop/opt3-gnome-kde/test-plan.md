# Test plan: the desktop, option 3, "GNOME 49 or KDE Plasma 6.7"

Trial `desk-heavy`, branch `trial/desk-heavy`, made from the alpha commit `d48e75f`. Written before any implementation. Results go to `results.md` beside this file.

## The option, in the audit's words
Third audit, section 6.3 (`docs/plans/third-audit.md`):

> **GNOME 49 or KDE Plasma 6.7.** Both are packaged. Against: they are large, and their D-Bus and polkit services overlap the broker.

And the constraint the audit puts on any desktop (6.1, 6.7):

> With load-time verification enforced, the host runs only files in the release's signed list. [...] Pre-installing them needs two things: a host class of packages, listed in the release manifest; a revised decision G.

> The kernel's list holds at most 65,536 lines; a desktop set must fit in it.

## What the option must achieve
1. A person can log in to the desktop and work (a terminal, a browser) on a host that runs **only** listed, immutable files: load-time verification in `enforce`, securelevel 2.
2. The desktop's files fit the verification list (65,536 lines; 65,536 distinct hashes in the kernel's table) together with the base system and the X sets.
3. It keeps PukaraBSD's invariants: nothing unverified runs in the host or persists across a reboot; the broker stays the only path from a cell to a privileged effect (plan 26, `docs/specs/broker-protocol.md`); a failure fails closed.
4. It is measured against the two "against" claims: size, and the overlap of its D-Bus and polkit services with the broker.

## Environment
- Host: 16 processors, 30 GB, no hardware virtualization: QEMU under TCG. No GPU: the guest has `-vga std` on UEFI, so OpenBSD's `efifb` and X's `wsfb` driver; Mesa's software renderer only.
- Image: the trial's copy-on-write layer over the alpha image (`pukara.qcow2`: OpenBSD 8.0 amd64 with the prototype kernel, encrypted root, Secure Boot with test keys, 24 GB disk with the installer's automatic layout, `/usr/local` mounted `wxallowed`, `/tmp`, `/home`, `/var` `noexec`).
- Inputs: the X sets in `build/trials/shared/xsets/` (checked with `signify -C`); packages from the signed OpenBSD 8.0 package index (`SHA256.sig` verified under `upstream/openbsd-80-pkg.pub`, each file's hash checked against it, the logic of `scripts/alpha/fetch-packages.py`).
- Signing: the trial's copy of the test key `pukara-test-release.sec`, on the host only.
- Harness: `vmslot`, `pkrsession.py` (single-user `--persist` for maintenance; `--display` and the Python API for screenshots and keyboard input).

## Part A: measure (both desktops)
A script on the branch, `scripts/trials/desk-heavy/measure-closure.py`, run on the host, for the `gnome` meta package (`gnome-49p8`) and the `kde-plasma` meta package (`kde-plasma-6.7.5p0`), each alone and each with a terminal and `firefox-esr`. It resolves the closure from `@depend` lines (as `fetch-packages.py` does), downloads and verifies each package, reads every archive without extracting it to disk or running anything from it, and writes, per closure:
- packages, download size (sum of `.tgz` sizes), installed size (sum of file sizes in the archives);
- files the verification list would hold, by the spec's rules (any execute bit, or an ELF `ET_EXEC`/`ET_DYN`; hard links under their own name), as lines and as distinct hashes, alone and added to the alpha list (919) and the X sets; against 65,536;
- ELF programs with `PT_OPENBSD_WXNEEDED` (0x65a3dbe7); libraries that carry a JIT (SpiderMonkey in `gjs`/`gnome-shell`, the QML engine in Qt, LLVM in Mesa), by symbol and string evidence, labelled as evidence, not proof;
- set-user-ID and set-group-ID files (packing list `@mode` and tar header modes);
- services: `rc.d` scripts (`@rcscript`), D-Bus system and session services (`share/dbus-1/{system-services,services}`), system bus policy files, polkit actions (`share/polkit-1/actions/*.policy`) with their default authorizations, `@newuser` accounts, install-time commands (`@exec`);
- files larger than the kernel's 1 GiB hashing limit;
- the overlap with the broker: each polkit action classed by what it changes, and set against the broker's closed list of operations (decision BF).

Output: `docs/research/trials/desktop/opt3-gnome-kde/measure/*.txt` and a JSON file; the closure with each package's verified hash, so the numbers can be reproduced.

## Part B: run one of them
Plasma is tried, because it is the one more likely to start without a GPU: `kwin_x11` can run with compositing off (`KWIN_COMPOSE=N`) and Qt Quick has a software scene graph (`QT_QUICK_BACKEND=software`); SDDM is not packaged, so it starts from `xenodm` (X sets) with `startplasma-x11` in `~/.xsession`. GNOME's `mutter` cannot run without OpenGL at all (only Mesa's software rasterizer) and 8.0 holds `gnome-session` at 49alpha1 and `gdm` at 48; it is measured, not run, unless time remains.

Host class, at maintenance time (`--single-user --persist`), in this order:
1. A FAT disk with the X sets and the package closure (`kde-plasma`, `konsole`, `firefox-esr`), mounted read-only.
2. Inventory of every regular file before (path, mode, flags).
3. Extract the X sets (`tar xzphf`), then `pkg_add` from the disk (pkg_add checks each package's signature again).
4. Inventory after; the new or changed regular files that the list rules select; their hashes, modes and the first bytes for the ELF type, to `$PKR_OUT`.
5. On the host: merge into the image's list in the spec's exact format (`SHA256 (PATH) = HEX`, sorted by PATH in code-point order, one line per path), check it, sign it with the test key (`signify -S`), and verify it with the public key.
6. Second maintenance boot: install the list and its signature; `chflags schg` every newly listed file; check with `check-immutable.sh`.
7. A desktop user (`desk`, in no privileged group), `xenodm` enabled, the services the packages ask for enabled (`messagebus`, and whatever `pkg_add` prints as required).

## Tests
Each result is PASS, FAIL, BLOCKED (with the reason) or NOT RUN. Evidence: log path, run stamp, the lines.

### W1: inputs and counts
- Steps: run `measure-closure.py`; record the index signature check, the number of packages, their verified hashes, and the counts listed in Part A.
- Expected: both closures resolve from the signed index alone; every package verifies.
- PASS if every input verifies and every count is produced by the script, for both desktops. FAIL if a package does not verify or a dependency is missing from the signed index.

### W2: install as a host class
- Steps: Part B steps 1 to 7.
- Expected: `pkg_add` succeeds; the signed list verifies on the host; at the next boot `rc.securelevel` loads it (`vexec-status` shows the new hash count) and every listed file is immutable.
- PASS if all of: `pkg_add` exit 0 for each package; merged list well formed (format rules 1 to 4), at most 65,536 lines; `signify -V` passes in the guest; `vexec-status` shows `mode=enforce` and a hash count equal to the list's distinct hashes; `check-immutable.sh` exits 0. FAIL otherwise, with the step.

### W3: the session starts under enforce at securelevel 2
- Steps: multi-user boot with a display. Check `kern.securelevel=2` and `vexec-status mode=enforce` in the same boot. Log in as `desk` at the `xenodm` greeter by typed keys. Screenshots every 30 s; `ps` of the session; `dmesg | grep vexec:`.
- Expected: the Plasma panel and desktop appear (screenshot), `kwin_x11`, `plasmashell`, `ksmserver`, `kded6` running.
- PASS if a screenshot shows the Plasma shell, in a boot where securelevel 2 and enforce are shown. FAIL if it does not start within 45 minutes after login, with the exact place it stopped (last process started, last log line, any `vexec:` refusal). BLOCKED if the cause is the emulator and not the system (shown, for example, by the same stop under `report`).
- Positive control: X itself and `xterm` (X sets only) start under the same boot, so a stop in Plasma is not a stop of X.

### W4: a terminal and Firefox ESR render a page
- Steps: in the session, start `konsole`, type a command; start `firefox-esr file:///usr/local/share/doc/pkg-readmes/...` or a local test page with a known title.
- PASS if screenshots show the terminal with the command's output and Firefox showing the page's text. FAIL with the reason (refusal, crash, timeout after 20 minutes each).

### W5: isolation between clients of the same user
- Steps (X11): with `konsole` focused, a second client of the same user runs `xinput test-xi2 --root` (keystrokes) and `xwd -root` (screen) while text is typed by QMP into the terminal.
- PASS if the second client gets neither the keystrokes nor the screen. FAIL if it gets either (expected on X11).
- Wayland: Plasma's `kwin_wayland` needs DRM/KMS or its virtual backend. If `kwin_wayland --virtual` runs, test whether a second client can capture the screen (`spectacle -b -n -f -o`) or read keys. Otherwise BLOCKED with the reason.

### W6: VT switch
- Steps: from the running X session, `ctrl-alt-f1` by QMP, screenshot; `ctrl-alt-f5`, screenshot.
- PASS if the first screenshot shows the text console and the second the desktop again.

### W7: costs
- Files and hashes on the list, `WXNEEDED` programs, set-ID files, daemons and services started, download and installed size (Part A); on the guest: `df` before and after, the time from login to the panel, memory in use after the session settles (`vmstat`, `top`), boot time to `login:` before and after, the time `rc.securelevel` takes to load the list.
- Recorded, not judged PASS/FAIL, except: FAIL if the list does not fit.

### W8: the image's gates
- Steps: after the host class is in place, run the gates (`check-immutable`, `check-setuid`, `check-listening`, `check-sysctl`) in a multi-user boot, with the session's daemons running.
- PASS per gate if it exits 0. The expected failure is `check-setuid` (new set-ID files that the alpha's inventory does not hold) and perhaps `check-listening`; each difference is listed.

### W9: vexec refusals, each explained
- Steps: collect every `vexec:` line (console log, `dmesg`, `/var/log/messages`) from W2 to W6.
- PASS if every line is explained (which file, why, what it cost). FAIL if a refusal is not explained. Zero lines is a result only if the counter `refused=` is read too.

### Tests of this option
- **H1, capacity.** Base + X sets + each closure, as lines and as distinct hashes, against 65,536. In the guest, `pukara-kctl vexec-status` reports the hash count loaded. Positive control: the alpha list (919) loads on the unmodified image.
- **H2, prediction.** The list predicted on the host from the archives equals the guest's inventory of new files; each difference (files made by install scripts, samples, caches) is explained.
- **H3, enforcement holds after the host class.** As root under enforce: an exact copy of a listed desktop program in `/usr/pukara/test-work` is refused ("not immutable"); an unlisted program there is refused ("not listed"); the listed original runs (positive control); the counter rises by the refusals.
- **H4, the polkit and D-Bus path.** On the running system: the system bus's activatable names, the polkit actions (`pkaction`) and their defaults, which mechanisms run as root. Static: Part A's classification against the broker's closed list.
- **H5, what a cell can reach.** From a cell (`pukara-kctl cell-exec`, an unprivileged user), call the system bus (`dbus-send --system ... ListNames`) and one method a polkit action marks `allow_any`. Positive control: the same call from the host as that user. PASS (for the invariant "a cell reaches privilege only through the broker") if the cell is refused; FAIL if it reaches a root mechanism.

## Positive controls, summed up
- The alpha list loads and `vexec-test.sh`'s premise holds on the unmodified image (H1).
- X and `xterm` from the X sets start in the same boot as Plasma (W3).
- The listed original program runs where its copy is refused (H3).
- The host side of the D-Bus call (H5).
- A refusal is read from the kernel's log line and the counter, never from a tool's exit status alone.

## What cannot be tested here, and why
- Graphics hardware, laptops, suspend, Wi-Fi, sound, cameras: none in QEMU here. Any statement about them is BLOCKED.
- Speed: TCG emulation is many times slower than hardware; times are recorded as measured here, not as a person would see them.
- Wayland sessions on real DRM/KMS: QEMU's standard VGA has no KMS driver in OpenBSD; at most the virtual or nested backend.
- GNOME's session at run time, unless time remains after Plasma: mutter needs OpenGL, which here is only Mesa's software path.
- Upstream fixes: none are written; a suspected OpenBSD bug goes to the trial's private notes only.
