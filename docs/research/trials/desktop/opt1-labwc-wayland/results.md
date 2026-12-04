# Desktop option 1, Wayland with labwc: results

Trial `desk-labwc`, branch `trial/desk-labwc`. Test plan:
[test-plan.md](test-plan.md). Every result says PASS, FAIL, BLOCKED or
NOT RUN, with the log it comes from. Logs named `build/...` are under
`build/trials/desk-labwc/` (not tracked); the run stamps in them identify
the boot.

## Verdict

**Not fit as configured; workable only with a confined second client
model.** labwc runs under vexec `enforce` at securelevel 2 with no
refusals, the class installs within the list's rules, and seatd's VT
path works. But any client of the same user can read keystrokes through
a layer-shell overlay, even under the hardened `rc.xml` (X2), and can
trace the user's own processes (X3). The boundary that holds is the Unix
user (X9) and the security-context socket (W5d). No real graphics was
tested.

Logs: chain of 2026-12-03 (`notes/logs/install-3.out`, `b3.out`,
`display.out`, `chain.out`), out disks in
`build/work/session-out/desk-labwc-{install,display}/`. The b3 boot hung
at X4 (unmount gave no answer for 600 s), so its out disk is empty and
the harness elided part of the W5 output (`[...]` in `b3.out`); results
below use only what the console log shows.

| Test | Result | Evidence |
|---|---|---|
| W1 inputs | PASS | `notes/logs/fetch-core.log`, below |
| W2 install as host class | PASS | `install-3.out`; out disk `check-immutable.txt` ("immutable files: 1735, all on the verification list"), `added-not-on-disk.txt` empty |
| X1 host list vs installed | PASS for the class | `selected-not-listed.txt` holds only `/bsd`, `/bsd.base`, `/bsd.booted`; `listed-not-on-disk.txt` one line, `/dev/MAKEDEV`: base-release items, not class files |
| W3 labwc session, ordinary user | PASS (B3 headless, B2 nested in Xorg) | `b3.out` (w3.png, mode=enforce, securelevel 2); `shots/...-07-labwc-nested.png`, `-08-labwc-nested-typed.png` |
| W3 positive control (unlisted foot refused) | NOT RUN | none found in logs |
| W4 foot and Firefox ESR on Wayland | PASS | `b3.out` lines 57-84 (firefox.png; firefox-esr listed as a Wayland toplevel) |
| W5a(1) wev with focus | PASS | `b3.out`: "wev key events: 26; text: wev-sees-this" |
| W5a(2) wl_keyboard without focus | PASS (nothing captured) | `b3.out`: "keys captured: ''" |
| W5a(3) overlay keyboard capture, stock config | FAIL (attack succeeds) | `display.out` l.139: captured `secret-typed-on-the-keyboard`; B2 overlay captured '' (l.264) |
| W5b screen capture, normal socket | NOT SHOWN (output elided) | `b3.out` "victim-2.png taken" only; grim result in the lost out disk |
| W5c virtual keyboard injection | FAIL (attack succeeds) | `b3.out`: 13 characters typed into wev through a virtual keyboard |
| W5 foreign toplevel | FAIL (6 windows of other clients listed) | `b3.out` l.59-65 |
| W5d security-context socket | PASS for what is shown | `b3.out`, `b3-restricted`: overlay, toplevels NOT OFFERED; x9 agent through the shared socket: virtual keyboard, toplevels, layer shell NOT OFFERED, wl-paste got nothing (killed at 10 s) |
| W6 VT switching | PASS (seatd USL path, B4); real case BLOCKED | `display.out` l.141-172: seatd "Switching from VT 1 to VT 2", then "Activating VT" back; shots 01-05. DRM master drop not testable |
| W7 costs | PASS (recorded) | Implementation below; out disk `df-*`, `du-after.txt`, `setid-new.txt` (3 set-ID: xlock, xterm, swaylock); b3 memory: labwc 47 MB RSS, Firefox ~340 MB main |
| W8 image gates (`check-*.sh`) | NOT RUN | only `check-immutable` in W2 |
| W9 vexec refusals | PASS (none) | `display.out` and `b3.out`: `mode=enforce hashes=1603 refused=0` at start and end |
| X2 hardened rc.xml | FAIL for keyboard capture | `display.out` l.225: overlay still captured keys (layer shell kept for fuzzel) |
| X3 same-user ktrace | FAIL (attack succeeds) | `b3.out`: cat's trace holds "Secret-3 read by ktrace" |
| X4 Python WXNEEDED route | NOT RUN (guest hung at this step) | `b3.out` 10:50:19Z to 11:40:20Z |
| X5 class enforced like base | NOT RUN | none found in logs |
| X6 Xwayland | NOT RUN | |
| X7 B1 DRM autocreate | PASS (error recorded) | `display.out` l.56-58: "Found 0 GPUs", "unable to create backend" |
| X8 65,536 limit | PASS | `notes/logs/x8-host-class.log` |
| X9 a second Unix user | PASS (isolated) | `b3.out`: socket EACCES, ktrace and kill EPERM |

## Rubric

- **Security.** Weak inside one user. With the stock config every
  same-user client can inject keys, list and close windows and capture
  keystrokes through an overlay; `<privilegedInterfaces>` cuts injection
  but not overlay capture while layer shell stays for fuzzel; ktrace
  reads a same-user process's I/O whatever the compositor does. Strong
  between users and through security-context sockets. Untrusted programs
  (the agent) must run as another user or through a security-context
  socket; keep layer shell off that socket.
- **Soundness.** The install path is sound: signed inputs, list and scan
  agree for the class, 1,735 immutable files, zero refusals under
  enforce. Gaps: W8, X4, X5 unrun; the harness hung on unmount after X4.
- **Fitness.** Runs a usable session (foot, Firefox) in QEMU with pixman.
  Fitness on hardware is unproven.

## What QEMU proves, and what needs real Intel or AMD graphics

Proved here: packaging and install as a host class, vexec enforcement
with the session running, labwc's protocol policy (backend-independent),
same-user and cross-user attacks, seatd's VT switch through the USL
ioctls, libinput through wscons. Needs real hardware: inteldrm/amdgpu
with the DRM backend, GPU rendering, DRM master drop and reacquire on VT
switch (decision Q's approval screen), suspend/resume, hotplug,
real input devices, performance and power. The section at the end
gives the detail.

## Facts

**F1, display in QEMU.** The guest has no DRM device: GENERIC attaches
drm only at inteldrm, radeondrm and amdgpu; QEMU's standard VGA ("Bochs")
is "not configured"; the console is efifb (2048x2048, 32 bits). So
wlroots' DRM backend has nothing to open (X7 records its error). What
works in QEMU is a headless output drawn by pixman (B3), a window in an X
server on wsfb (B2), and input from wscons devices through libinput (B4).
Evidence: `notes/logs/facts.out` (boot `session-20261203T033408Z`).

**F2, packages.** In the signed 8.0 index (13,060 packages): labwc 0.20.2,
wlroots 0.19.3 and 0.20.1, seatd 0.9.3p0, foot 1.28.0, fuzzel 1.15.0,
swaylock 1.8.5, grim 1.5.0, wev 1.1.0, wayland-utils 1.2.0, wl-clipboard
2.3.0, xwayland 24.1.13, firefox-esr 153.4.0. Not packaged: wtype,
wlrctl, ydotool, xdg-desktop-portal-wlr. The trial's own client
(`scripts/alpha/desktop/wlprobe.py`, standard library only) stands in for
wtype: it makes a virtual keyboard with its own keymap, as wtype does.
labwc's package depends on gtk+4, havoc, swaybg, swayidle and swaylock;
python 3.14 comes in through libinput-openbsd, xcb-util-errors and glib2.

**F3, VT switching, from the sources.** The seatd port patches
`terminal.c` for OpenBSD: it uses the kernel's USL compatibility ioctls
(VT_GETSTATE, VT_SETMODE with VT_PROCESS, VT_ACTIVATE, VT_RELDISP) and
WSDISPLAYIO_SMODE; it skips putting the keyboard in raw mode ("XXX ignore
for now"). libseat is patched to skip its builtin backend and to allow
the noop backend in automatic selection, which the patch calls "the only
one working on OpenBSD for now". The 8.0 kernel implements those ioctls
(`wsdisplay_compat_usl.c`, option WSDISPLAY_COMPAT_USL in GENERIC). The
wlroots port carries no session or VT patches. labwc binds Ctrl+Alt+F1 to
F12 to `wlr_session_change_vt`, which does something only when there is a
libseat session (DRM or libinput backends), not on the headless or X11
backends. So "VT switching is reported missing from seatd" is not what
the code says: the code is there; whether it works is W6.

**F4, labwc's policy on privileged protocols.** labwc 0.20.2 (source
checked against the port's distinfo hash) offers all 20 of its
privileged protocols to every client by default
(`rc.allowed_interfaces = UINT32_MAX`): screen capture
(wlr-screencopy, ext-image-copy-capture, export-dmabuf), virtual
keyboard and pointer, data control (clipboard), layer shell, foreign
toplevel, session lock, input method, output management and more. An
`rc.xml` block `<privilegedInterfaces>` narrows the list for ordinary
clients; clients that connect through a security-context-v1 socket get
none of them.

## W1, inputs

PASS. X sets from `build/trials/shared/xsets/` (signify-verified against
`openbsd-80-base.pub` by `make-host-class.py`); packages fetched with
`scripts/alpha/fetch-packages.py labwc seatd foot fuzzel swaylock grim wev
wayland-utils wl-clipboard firefox-esr` under the trial's PUKARA_BUILD:
97 packages, every one checked against the signed index and every member
against its packing list's @sha. Log: `notes/logs/fetch-core.log`;
report: `build/host-class/desktop/report.txt`.

| Source | Archives | Archive size | Regular files | Unpacked | Listed |
|---|---|---|---|---|---|
| X sets (xbase, xfont, xserv, xshare) | 4 | 89.0 MB | 5,476 | 275.0 MB | 294 |
| Packages | 97 | 413.1 MB | 10,916 | 1,333.5 MB | 522 |
| Total | 101 | 502.1 MB | 16,392 | 1,608.5 MB | 816 |

X8 (room for the rest of decision 6.2's host class): adding zathura,
zathura-pdf-mupdf, keepassxc and wireguard-tools (27 more packages, locked
in `upstream/SHA256.lock`) raises the class to 978 lines; the merged list
is 1,897 lines with 1,764 distinct hashes, leaving 63,639 lines of the
65,536. Log: `notes/logs/x8-host-class.log`. PASS.

## Implementation

All on `trial/desk-labwc`; each script says what it does at its top.

- `scripts/alpha/make-host-class.py`: builds a host class's list from X
  sets and a package closure. It verifies the X sets (signify, base key),
  the package index (signify, package key), every package's hash and every
  member against its packing list's @sha; applies the release's rules
  (functions of `make-release.py`: any execute bit, or ELF ET_EXEC/ET_DYN;
  hard links under their own names; symbolic links not listed); merges
  with the release's verified list (sorted by path, spec format), refuses
  clashes and lists over 65,536 lines; signs with the trial's test key;
  writes `added.manifest`, `setuid.add` and `report.txt` (per-source
  counts, set-ID files, WXNEEDED programs and the file system they land
  on, rc scripts, accounts, @exec commands).
- `scripts/alpha/host-class/install.sh` and `scan.pl`: the maintenance-time
  install in the guest (W2): checks securelevel 0 and mode off, verifies
  the new list with the installed public key, scans every regular file
  before and after with the same rules (perl, base system only), extracts
  the X sets as the installer does, runs `pkg_add` from the read-only
  package disk, compares what the scan selects with what the host listed
  (X1), installs list and signature, sets schg on every added path.
- `scripts/alpha/desktop/trial.py`, `scenarios.py`: the guest driver
  (harness `pkrsession.py`; FAT32 input disk, FAT output disk) and the
  normal-boot scenarios b3, b4, b2.
- `scripts/alpha/desktop/wlprobe.py`: a Wayland client in Python's
  standard library: globals offered, a focus-less key listener, a 1x1
  overlay layer surface with exclusive keyboard focus, a virtual keyboard
  (wtype's method), other clients' window list and close, and a
  security-context-v1 socket for a command.
- `scripts/alpha/desktop/guest/`: the shell side (session start and stop,
  W3 terminal, W4 Firefox, W5 attacks, X5, X9, the hardened `rc.xml`).

To reproduce: `. build/trials/desk-labwc/env.sh`, fetch as in W1,
`make-host-class.py --xsets build/trials/shared/xsets --packages
$PUKARA_BUILD/upstream/packages`, then `vmslot python3
scripts/alpha/desktop/trial.py install`, then `trial.py session b3`
(and `b4`, `b2`).

## What QEMU shows, and what only a laptop can

QEMU shows: the packages install as a host class under the list's rules
and limits; labwc, foot and Firefox run as an ordinary user under enforce
at securelevel 2 with nothing refused (or with the refusals W9 lists);
labwc's protocol policy, which is the same code whatever the backend;
what a second client of the same user, or of another user, can do; the
seatd and libseat side of VT switching, the kernel's USL ioctls, and
input through wscons and libinput.

Only a real Intel or AMD laptop shows: DRM and KMS (inteldrm, amdgpu)
with labwc's DRM backend, GPU rendering (GLES2 or Vulkan rather than
pixman), whether labwc gives the display back and takes it again when
the VT changes (DRM master drop and set, which is what decision Q's
reserved approval screen depends on), suspend and resume, hotplug of
monitors, real keyboards and touchpads, frame rate and power use, and
audio and camera for Firefox.
