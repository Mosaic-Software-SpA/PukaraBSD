# Results: the desktop, option 3, "GNOME 49 or KDE Plasma 6.7"

Trial `desk-heavy`, branch `trial/desk-heavy` from `d48e75f`. Test plan: [test-plan.md](test-plan.md) (commit `5d4b9bb`). Part A is complete for both desktops. Part B made one attempt, which stopped at the install (W2): no session ran.

## Part A: measurements (both desktops)

Script: `scripts/trials/desk-heavy/measure-closure.py`, run on the host with `python3 -I`. Output: [measure/](measure/) (`*-summary.txt`, `*-closure.txt` with every package's verified hash, `*-wxneeded.txt`, `*-setid.txt`, `*-services.txt`, `*-polkit.txt`, `*-exec.txt`, `*-jit.txt`, `*.json`). Logs: `build/logs/measure-20261203T033924Z.log` (the first full run) and the reruns of the same day after the refinements named in the commits.

Inputs: the package directory's `SHA256.sig`, verified with `signify -V -e` under `upstream/openbsd-80-pkg.pub`; each package's SHA-256 equal to its signed line (the functions of `scripts/alpha/fetch-packages.py`, imported); the X sets checked with `signify -C` under `openbsd-80-base.pub`.

| | KDE Plasma 6.7.5 (`kde-plasma`) | GNOME 49 (`gnome`) |
|---|---|---|
| packages in the closure | 426 | 367 |
| download | 2.0 GiB (2,145,988,976 B) | 934 MiB (979,026,412 B) |
| installed (files in the archives) | 6.1 GiB (6,531,992,424 B) | 3.1 GiB (3,290,445,101 B) |
| files | 192,761 | 99,900 |
| list lines for the closure (distinct hashes) | 4,335 (4,155) | 2,708 (2,679) |
| of which: PIE programs / shared objects / scripts / other / non-PIE | 1,058 / 2,820 / 388 / 68 / 1 | 785 / 1,699 / 190 / 34 / 0 |
| base (919) + X sets (294) + closure | 5,548 lines, 5,238 hashes: 8.5% of 65,536 | 3,921 lines, 3,762 hashes: 6.0% |
| largest listed file (kernel limit 1 GiB) | `libQt6WebEngineCore.so.2.1`, 300.8 MiB | `libwebkit2gtk-4.1.so.4.5`, 125.7 MiB |
| WXNEEDED programs | 25: `python3.14`, 19 Qt QML tools (`qml`, `qmlscene`, ...), `QtWebEngineProcess` and 3 other WebEngine tools | 20: **`gnome-shell`**, `gjs-console`, `gnome-extensions`, 3 `gnome-shell` helpers, `yelp`, `evolution-alarm-notify`, 10 WebKit programs, `python3.14` |
| shared objects carrying the marker (no effect) | 195 | 96 |
| JIT engines (by marker, in the engine's own library) | Qt QML V4 JIT (`libQt6Qml`), PCRE2 JIT; **LLVM 22 with `clang-repl` and `lli`** (pulled in by `qt6-qttools`) | SpiderMonkey 140 (`libmozjs-140`, used by `gnome-shell`), JavaScriptCore (two WebKitGTK versions), PCRE2 JIT |
| set-ID files added | 4: `pkexec` (4755 root), `polkit-agent-helper-1` (4755 root), `dbus-daemon-launch-helper` (4750 root:_dbus), `kscreenlocker_greet` (2755 :auth) | 5: `pkexec`, `polkit-agent-helper-1`, `dbus-daemon-launch-helper`, `camel-lock-helper-1.2` (4555 root), `libgtop_server2` (2555 :kmem) |
| rc.d scripts (not enabled by pkg_add) | 8 (messagebus, avahi x2, samba x4, saslauthd) | 10 (the same, gdm, saned) |
| new system accounts | 6 | 9 |
| D-Bus system services | 16, of which 14 activated as root | 8, of which 5 as root |
| D-Bus session services | 34 | 66 |
| polkit actions | 36 (19 `allow_active=yes`, 1 `allow_any=yes`) | 42 (16 `allow_active=yes`, 1 `allow_any=yes`) |
| install-time commands (`@exec`) | 19 | 18 |

With Firefox ESR and a terminal (the set Part B installs, `plasma-run`): 427 packages, 2.1 GiB download, 6.4 GiB installed, 4,351 lines (5,564 with base and X sets). GNOME with Firefox ESR: 368 packages, 1.0 GiB, 3.4 GiB, 2,724 lines (3,937). The X sets alone: 294 lines, 285 hashes, from 5,484 files (Mesa's `libgallium_dri.so` carries llvmpipe, an LLVM JIT).

### What the numbers say about the two "against" claims
**"They are large."** Both fit the verification list with room (6 to 9% of 65,536 lines). They do not fit the image's disk layout: the installer's automatic layout of the 24 GB alpha image gives `/usr/local` 2.3 GB (2.2 GB free), and Plasma needs 6.1 GiB, GNOME 3.1 GiB. Plasma's size comes in large part from packages a desktop session does not run: `llvm-22` (1,014 MiB, only through `qt6-qttools`), `qt6-qtwebengine` (437 MiB), `ffmpeg`, `boost`, `samba`, `opencv`, `vlc`, `gtk+2`.

**"Their D-Bus and polkit services overlap the broker."** Measured: Plasma adds 14 root mechanisms on the system bus (accounts, ConsoleKit, polkit, `openbsdisks2`, UPower, and KAuth helpers that signal or renice any process as root, save any file as root, read DMI tables, install fonts system-wide, change backlight and charge limits), GNOME 5 (accounts, ConsoleKit, polkit, UPower, the CUPS administration helper). Each is gated by polkit, whose administrator identity in the shipped `50-default.rules` is `unix-group:wheel`: a wheel member's password, cached for some actions (`auth_admin_keep`). None of these operations is in the broker's closed list (decision BF): the broker has no operation that runs a command, signals a host process, writes a host file, administers users or printers, or suspends the machine. So the overlap is not of the same operations; it is a **second path to privileged effects** beside the broker, with its own authorization (a password, or nothing for `allow_active=yes` and `allow_any=yes` actions), no count, no journal, no FIDO2 signature (plan 26, decisions BF, BG, BI, AJ). The table by class is in `measure/*-polkit.txt`.

### What the numbers add that the audit does not say
1. **JIT-capable interpreters on the host.** Both closures put Python 3.14 (with `ctypes`, and itself WXNEEDED) on the host list; GNOME adds `gjs-console` (WXNEEDED); Plasma adds `clang-repl`, `lli` and the QML runtimes. Load-time verification checks files, not anonymous memory (spec, "What is deliberately not checked"), so any of these can run machine code that no listed file holds. H6 tests it.
2. **GNOME's compositor is WXNEEDED, and so is its login screen.** `gnome-shell`, the process that receives every keystroke, runs with writable and executable memory allowed (it is on the `wxallowed` `/usr/local`), because SpiderMonkey needs it on OpenBSD. GNOME's own readme (`share/doc/pkg-readmes/gnome` in `gnome-49p8.tgz`) requires GDM as the login manager ("otherwise some key features like screen locking, session tracking... will not work properly"), and GDM's greeter is a `gnome-shell` too, so the WXNEEDED JavaScript engine also handles the password at login, before any user session exists.
3. **The X11 session only.** On OpenBSD 8.0 both run on X11: Plasma's readme starts `startplasma-x11` and calls Wayland "experimental"; GNOME's `gnome-session` is held at 49alpha1 and `gdm` at 48. So both inherit X11's lack of isolation between clients (W5).

### GNOME or Plasma, if this option were taken
| | Plasma | GNOME |
|---|---|---|
| login manager | xenodm from the X sets (SDDM is not packaged) | GDM required by its readme; its greeter is a WXNEEDED `gnome-shell` |
| the process that gets every keystroke | `kwin_x11`, not WXNEEDED | `gnome-shell`, WXNEEDED (SpiderMonkey) |
| root mechanisms on the system bus | 14 | 5 |
| native-code tools on the host list | Python 3.14, `clang-repl`, `lli`, QML runtimes | Python 3.14, `gjs-console` |
| size | 6.1 GiB, 426 packages | 3.1 GiB, 367 packages |

Neither is the smaller-and-safer of the two on every line: GNOME is half the size with a third of the root mechanisms, but runs a JIT with writable and executable memory in its compositor and its greeter; Plasma keeps its compositor and login screen free of WXNEEDED but brings LLVM and more root helpers. Part B runs Plasma, because it starts from the base system's xenodm without a second display manager.

## Part B: Plasma as a host class
Method (scripts on `trial/desk-heavy`; each boot under `vmslot`, logs in `build/trials/desk-heavy/build/logs/`):
1. `hostclass.py disk plasma-run`: a FAT32 disk with the 427 packages (each SHA-256 checked again against `measure/plasma-run-closure.txt`) and the four X sets (checked with `signify -C` against the release's `SHA256.sig`).
2. Boot 1, `hostclass.py install plasma-run kde-plasma konsole firefox-esr`: single-user (securelevel 0, verification off), persistent. `guest/hostclass-install.sh` moves `/usr/local` to the empty `/usr/obj` partition (deviation 1), takes an inventory of every regular file on the FFS mounts, extracts `xbase`, `xfont`, `xserv`, `xshare` and `xetc.tgz`, runs `pkg_add -I` from the package disk, and takes the inventory again: every new or changed file with its mode, ELF type, interpreter, WXNEEDED marker and, if it has an execute bit or is ELF `ET_EXEC`/`ET_DYN`, its SHA-256 (`guest/inventory.pl`).
3. `hostclass.py merge plasma-run`, on the host: refuses a change to any listed file, merges the new hashes into the list in the spec's format, sorted by path, checks both 65,536 limits, signs with the trial's test key (`signify -S`) and verifies; writes the paths to make immutable and the H2 comparison with Part A's prediction.
4. Boot 2, `hostclass.py finish plasma-run`: single-user, persistent. Installs the signed list, verifies it in the guest, `chflags schg` on every newly listed path, runs `check-immutable.sh`, creates the test user `desk` (login class `kde`, a random test password kept in the git-ignored trial directory), its `.xsession` (Plasma's readme, plus software rendering), `rcctl enable messagebus xenodm`.
5. Boot 3, `session.py`: a normal boot (enforce, securelevel 2) on a throwaway layer, with a display; H3 to H6 from the serial console, then the login typed into xenodm through QEMU's keyboard, W3 to W6 with screenshots, then W8, W7, W9. Each phase records the refusal counter before and after.

Deviations: **`/usr/local` moved to a larger partition** in boot 1. The 24 GB image's `/usr/local` (2.3 GB) cannot hold 6.4 GiB, so `hostclass-install.sh` swapped it with the empty 8.1 GB `/usr/obj` (same options, `wxallowed,nodev`); this step worked (`partb/fstab-before.txt`, `partb/fstab-after.txt`). The boot-3 settings in `session.py` (video memory capped at 4 MB, software rendering, no compositing, the login typed through QEMU's keyboard) were never reached.

### What happened
Boot 1 waited for a guest slot from 05:35 to 06:14 UTC, then ran (`partb/boot1-install.log`, `partb/steps.txt`; console `build/trials/desk-heavy/build/logs/session-20261203T061405Z-hc-install-plasma-run-s.console.log`):
- single-user, `kern.securelevel=0`, `mode=off`; the package disk had 428 files (427 packages and `quirks`);
- `/usr/local` relocated (1 s); inventory before: 9,740 regular files (5 s); X sets and `xetc.tgz` extracted (18 s);
- `pkg_add -I` processed the whole dependency tree, added 72 of the 427 packages, and stopped 152 s in, while extracting the 73rd (`duktape-2.7.0p1`), with **`Out of memory in perl:util:safesysrealloc`**, exit 1 (`partb/pkg_add.log`, line 401). The guest had 4,046 MB of memory. The likely cause is the data size limit of the single-user shell, but I have not checked it: the single-user shell runs before `rc` and any login class.
- Also, `quirks-7.227` was not installed ("can't resolve updatedb-0p0"). That is my disk builder's fault: it copied `quirks` without its dependency. `pkg_add` carried on without it.

The script stopped there, as designed (`HOSTCLASS-INSTALL FAILED: pkg_add exit 1`). Merging, signing, `schg`, the list in the guest and the session were never reached. The trial's image layer was restored from `pre-install.qcow2`. The obvious next attempt (not run, per the coordinator's one-attempt limit) is the same boot with `ulimit -d` raised in `hostclass-install.sh`, or `pkg_add` in batches, with `updatedb` on the disk. After that, boots 2 and 3 are scripted and committed (`hostclass.py merge|finish`, `session.py`).

## Tests
| Test | Result | Evidence |
|---|---|---|
| W1 inputs and counts | **PASS** (both) | every package of both closures checked against the signed index, X sets against `SHA256.sig`; counts above; `measure/*-summary.txt`, `*-closure.txt` |
| W2 install as a host class | **FAIL** (as run) | `pkg_add` out of memory after 72 of 427 packages (above); `partb/pkg_add.log`, `partb/boot1-install.log` |
| W3 session under enforce at securelevel 2 | **BLOCKED** by W2 | no host class, so no session. The unmodified image's baseline boot: `mode=enforce hashes=798 refused=0`, `kern.securelevel=2` (`build/trials/desk-heavy/build/logs/session-baseline-20261203T033742Z.out`) |
| W4 terminal and Firefox ESR | **BLOCKED** by W2 | |
| W5 isolation between clients | **BLOCKED** by W2 | Static: on 8.0 both desktops run on X11 only (Plasma's readme calls Wayland experimental; GNOME's session is held at 49alpha1), so the X11 property that any client of a display can read its keystrokes and screen would apply. Not measured here; `session.py` and `w5-decode.py` are ready to measure it |
| W6 VT switch | **BLOCKED** by W2 | |
| W7 costs | **PARTIAL**: disk only | Plasma with Konsole and Firefox: 2.1 GiB download, 6.4 GiB installed, 2.4 GiB the kernel hashes on first use, 4,351 list lines; GNOME 1.0 GiB, 3.4 GiB, 1.3 GiB, 2,724 lines (`measure/*-summary.txt`). Memory and start time: BLOCKED |
| W8 the image's gates | **BLOCKED** by W2 | Prediction from Part A: `check-setuid` fails on 4 new set-ID files (Plasma) or 5 (GNOME) |
| W9 vexec refusals | **BLOCKED** by W2 | none in the baseline (`refused=0`). `vexec-explain.py` is ready |
| H1 capacity | **PASS** on the host; guest part BLOCKED | 5,564 lines / 5,254 hashes (Plasma run set), 3,937 / 3,778 (GNOME with Firefox), against 65,536. Positive control: the alpha list loads (798 hashes, baseline) |
| H2 prediction against the guest | **BLOCKED** by W2 | no inventory after the install |
| H3 enforcement after the host class | **BLOCKED** by W2 | |
| H4 polkit and D-Bus path | **static part done**; runtime BLOCKED | `measure/*-polkit.txt`, `*-services.txt`, `*-bus-policy.txt` |
| H5 what a cell can reach | **BLOCKED** by W2 | Static: the bus policy lets any user call every root mechanism (`measure/*-bus-policy.txt`), Unix sockets cross cells (`cell-interface.md`), and `org.freedesktop.accounts.change-own-user-data` is `allow_any=yes`. So a cell running as a user would probably reach accounts-daemon (root). This is the first thing a rerun should test |
| H6 native code outside the list | **BLOCKED** by W2 | Static: Python 3.14 (WXNEEDED, `ctypes`), `clang-repl`, `lli` on the Plasma list; `gjs-console` and Python on GNOME's |

## Rubric
**Security: fails by analysis; not tested in a guest.** The packages fit the verification list, but the host class undoes two of PukaraBSD's invariants by design. (1) "The host runs only the signed release": the list would hold general native-code runners, Python 3.14 with `ctypes` (itself WXNEEDED on a `wxallowed` mount), `clang-repl` and `lli` (Plasma), `gjs-console` and a WXNEEDED `gnome-shell` (GNOME). Load-time verification checks files, not anonymous memory, so any user can run machine code that no listed file holds. (2) "Privilege only through the broker": 14 (Plasma) or 5 (GNOME) root mechanisms on the system bus, which any user may call, each gated by polkit with a wheel password or nothing (`allow_active`, `allow_any`), with no count, no journal, no FIDO2 signature, and none of their operations on the broker's closed list. Add set-ID helpers that fail `check-setuid`, and X11 without client isolation. None of this was exercised in a guest (H5, H6 BLOCKED).

**Soundness: not shown.** The one install attempt failed (W2), so no part of the session was tested. The failure is in the maintenance-time procedure (one `pkg_add` of 427 packages in single-user mode), is probably fixable by raising a limit or batching, and says nothing yet about Plasma under enforce.

**Fitness: poor.** Each release would mean verifying 427 packages (Plasma) or 367 (GNOME), fetching 2.1 or 1.0 GiB, and installing 6.4 or 3.4 GiB, nearly three times the 24 GB image's `/usr/local` for Plasma, so the disk layout must change. Every release would also need a review of 14 or 5 root D-Bus services and 36 or 42 polkit actions. Plasma's size comes in large part from packages the session does not use (LLVM 22, 1,014 MiB, through `qt6-qttools`). The host-class tooling written here: `hostclass.py` 349 lines, two guest scripts 136, `inventory.pl` 108; three boots per change (install, finish, normal boot).

**Verdict: option 3 does not keep the invariants as packaged.** This rests on Part A's measurements, not on a run, because the Part B session never started. Making it acceptable would mean removing Python, LLVM and `gjs` from the host list, locking polkit down so that no root mechanism acts outside the broker, and dropping the set-ID helpers. That is no longer "packaged", the option's only argument for. If option 3 were taken anyway, GNOME is smaller and has fewer root mechanisms, and Plasma keeps JIT memory out of its compositor and login screen. What would settle Soundness: a rerun of boot 1 with the limit raised, then `hostclass.py merge` and `finish` and `session.py`, which are ready, with H5 (a cell calling accounts-daemon) and H6 (`ctypes` under enforce) first.
