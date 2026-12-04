# Results: the desktop, option 2, X11 with Xfce, as a host class

Status: complete except W4, which did not pass (see W4). Run 3 was cut off
after boot and adds nothing.

Test plan: [test-plan.md](test-plan.md). Branch `trial/desk-xfce`. Evidence
under `build/trials/desk-xfce/` (git-ignored) is named by path; the files
in this directory are copies of the small ones.

## 1. Verdict

Not fit yet as written; sound in what it adds to the trusted base, weak
in isolation between one user's programs.

- Security. Under enforce at securelevel 2 the desktop runs with every
  new file listed and flagged (W2, D1 to D3), nothing from the desktop
  was refused (W9), and it runs with `wxallowed` off (D4b). Within one
  user there is no boundary: any client holding the cookie read the
  typed text by XInput 2 and dumped the whole screen (W5a, W5b). The
  only boundary is the cookie: another user, or a client without it, is
  refused (W5 controls); untrusted clients under the SECURITY extension
  are cut off (D5), but nothing here starts clients that way.
- Compared with labwc (option 1). There a same-user client could also
  capture keys, so on keystrokes the two options end alike. X11 is worse
  by design rather than by accident: capture and screen dumps are
  ordinary, documented requests of the core protocol and XInput 2, open
  to every client with the cookie, with no compositor in the way that
  could be tightened later. Neither option isolates one user's programs;
  that has to come from separate users or from the SECURITY extension.
- Soundness. The build is reproducible (D3a) and every entry has its
  provenance (D1); `check-setuid.sh` fails for an explained reason (W8).
  Interpreted code outside the check stays large (D6).
- Fitness. The desktop, a terminal and the text console work (W3, W6).
  Firefox did not show a local page in run 2, in either session, within
  3,600 s (W4), so the browser, the main business use, is not shown to
  work. `/usr/local` is 92 % full after install (W2).

## 2. What was built

The host class is made by four steps, each a subcommand of
`scripts/alpha/desktop-hostclass.py` (`all` runs them in order):

1. `inputs`: verify the inputs and index them. The X sets come from
   `fetch-release.sh xsets` (signify-checked against the release's
   `SHA256.sig`, and against `upstream/SHA256.lock`); the package closure
   from `fetch-packages.py` (each package in the mirror's signed `SHA256`
   list and in the lock). Every member of every X set, of `xetc.tgz` inside
   `xbase80.tgz`, and of every package is read and hashed; package members
   are checked against the package's own `@sha`. Output `inputs.tsv` (one
   line per file: path, hash, mode, owner, group, size, kind, selected by
   the list's rules, `WXNEEDED`, source) and `inputs-summary.txt`.
2. `install`: one maintenance boot of the image (`boot -s`, persistent
   layer). The job `jobs/desktop-install.sh` records the state before,
   extracts the X sets and `xetc.tgz`, runs `pkg_add` from a FAT package
   disk (signatures checked, no `-D unsigned`), adds the desktop user,
   records the state after, and reports every new or changed file the list
   rules select, with its hash (`jobs/desktop-walk.pl`).
3. `list`: on the host. Accept a reported file only if the verified inputs
   hold the same hash for the same path (D1); merge into the image's list
   without changing an existing line; check the spec's format; sign with
   the trial's test release key.
4. `flag`: a second maintenance boot installs the new list and signature
   over `/etc/pukara/vexec.manifest{,.sig}`, verifies them with the image's
   own key, sets `schg` on every listed file, and runs
   `check-immutable.sh`.

Then `scripts/alpha/desktop-test.py run` boots the result multi-user with
a 1280x800 display and runs W3 to W9, D2 and D5 (D4b with
`--no-wxallowed`).

Rebuild from scratch (in a trial made with `mktrial`, after
`. build/trials/NAME/env.sh`): `fetch-release.sh xsets`,
`fetch-packages.py xfce firefox-esr xfce4-terminal` (see 7 for two
hazards), `vmslot python3 scripts/alpha/desktop-hostclass.py all`, then
`vmslot python3 scripts/alpha/desktop-test.py run`.

## 3. Results

| ID | Result | Evidence |
|---|---|---|
| W1 | PASS | `inputs-summary.txt` (copy here); `work/desktop/inputs.tsv` |
| W2 | PASS | `work/desktop/install-out/`, [list-report.txt](list-report.txt) |
| W3 | PASS | [w3-desktop.png](w3-desktop.png), run 1 |
| W4 | terminal PASS; Firefox FAIL (page not shown) | run 2 `notes/test-2.out`, `shots/` |
| W5 | attacks succeed (a, b); controls pass | [w5a-terminal.png](w5a-terminal.png), [w5b-xwd-root.png](w5b-xwd-root.png), run 2 |
| W6 | PASS | [w6-console-f1.png](w6-console-f1.png), run 1 |
| W7 | measured | below; run 1 `guest/` |
| W8 | 3 PASS, `check-setuid.sh` FAIL (explained) | run 2 `results.json` |
| W9 | PASS: no refusal from the desktop | run 2 `results.json` |
| D1 | PASS | [list-report.txt](list-report.txt), [tests/d1-control.sh](tests/d1-control.sh) |
| D2 | PASS (D2b errno `ETXTBSY`) | run 2 `results.json` |
| D3 | PASS | `work/desktop/list`, `work/desktop/list-again` |
| D4a | measured | below |
| D4b | PASS | [d4b-firefox-no-wxallowed.png](d4b-firefox-no-wxallowed.png) |
| D5 | measured: untrusted clients cut off | run 1 `results.json` |
| D6 | measured | below |
| D7 | measured | `work/desktop-extras/inputs-summary.txt` |

### W1. Inputs

The four X sets and the closure of `xfce firefox-esr xfce4-terminal`
(179 packages), every file signature-checked and in the lock.

| input | compressed bytes | installed bytes | files | selected | set-ID | `WXNEEDED` |
|---|---:|---:|---:|---:|---:|---:|
| xbase80 | 48,710,086 | 180,045,505 | 854 | 225 | 2 | 0 |
| xshare80 | 4,677,743 | 23,739,549 | 3,267 | 7 | 0 | 0 |
| xfont80 | 23,575,174 | 35,814,088 | 1,203 | 0 | 0 | 0 |
| xserv80 | 12,021,505 | 35,398,660 | 161 | 62 | 0 | 0 |
| 179 packages | 591,152,451 | 2,062,554,819 | 47,151 | 1,126 | 5 | 77 |
| total | 680,136,959 | 2,337,552,621 | 52,636 | 1,420 | 7 | 77 |

The 1,420 selected files have 1,406 distinct hashes. Largest installed:
firefox-esr 361 MB, ffmpeg 305 MB, boost 249 MB, xbase 180 MB, icu4c
119 MB, python 104 MB, gtk+3 61 MB, gtk+4 59 MB. Most selected files per
input: xbase 219, gst-plugins-bad 107, python 84, boost 74, xserv 62.

### W2. Install as a host class

One maintenance boot, `boot -s`, persistent layer: exit 0 after 756 s
(console `build/trials/desk-xfce/build/logs/session-20261203T053412Z-desktop-install-s.console.log`,
host log `notes/install-2.out`, job output `work/desktop/install-out/`).

- W2a PASS: the four X sets and `xetc.tgz` extracted in 17 s without an
  error.
- W2b PASS: `pkg_add -I -x` installed the closure from the package disk
  in 562 s, exit 0, with the package signatures checked against
  `/etc/signify/openbsd-80-pkg.pub` (no `-D unsigned`). `pkg_info` lists
  179 packages, among them `xfce-4.20.0p0`, `firefox-esr-153.4.0` and
  `xfce4-terminal-1.2.0`. The first attempt failed (see 7).
- W2c PASS: the guest reported 1,420 new files the list rules select,
  with hashes: the same number the inputs step predicted from the
  archives alone.
- W2d PASS: the merged list has 2,339 lines (919 + 1,420) and 2,204
  distinct hashes (798 + 1,406), 3.4 % of the 65,536 the kernel holds.
  All 919 lines in place are kept byte for byte; the format checks
  (line syntax, 64 lowercase hex digits, LF, no blank line, code-point
  order, each path once) pass on the bytes signed; the signature verifies
  under the test release key ([list-report.txt](list-report.txt)).
- W2e PASS: the flag boot (`desktop-hostclass.py flag`, exit 0 after
  77 s, log `work/desktop/flag.log`, console
  `build/trials/desk-xfce/build/logs/session-20261203T055323Z-desktop-flag-s.console.log`)
  verified the new list with the image's own key, found all 919 lines in
  place in it, installed it, set `schg` on all 2,339 listed files (0
  failed, 0 skipped), and `check-immutable.sh` reported "immutable
  files: 2339, all on the verification list".
- W2f PASS: no other disk was needed. Disk used, before and after:

| file system | size | used before | used after | free after |
|---|---:|---:|---:|---:|
| /usr/local | 2,415,902 KB | 144 KB | 2,096,796 KB | 198,312 KB (92 % full) |
| /usr/X11R6 | 656,814 KB | 2 KB | 276,712 KB | 347,262 KB (45 %) |
| /var | 1,294,718 KB | 6,330 KB | 15,566 KB | 1,214,418 KB |
| / | 612,654 KB | 100,522 KB | 101,344 KB | 480,678 KB |

The class fits on the image's layout as it is, with 198 MB left on
`/usr/local`. Updating it in place (R4) needs room for a second copy of
the files that change, which `/usr/local` does not have for anything
large (Firefox alone is 361 MB). `/usr/local` is mounted `wxallowed`
and `nodev`; `/tmp`, `/home` and `/var` stay `noexec` (the user's
`~/.xinitrc` is read by `sh`, so it needs no execute bit).

### D1. Provenance of every new entry: PASS

All 1,420 reported files were accepted because the verified inputs hold
the same hash for the same path; none needed matching by content, none
was refused. Positive control
([tests/d1-control.sh](tests/d1-control.sh), output
`work/desktop-d1-control/list.out`): on a scratch copy, a planted
`/usr/local/bin/desk-planted` and a changed hash for
`/usr/local/bin/xfce4-terminal` were both refused ("not in the verified
inputs") and neither reached the list.

### D3a. The list is reproducible: PASS

`desktop-hostclass.py list` run twice from the same inputs gave
byte-identical lists (sha256 `c2c8481b...`) and signatures (sha256
`d639f4c8...`); Ed25519 signatures are deterministic.

### W3. The desktop under enforce at securelevel 2: PASS

Run 1 (`work/desktop-test/desktop-test-20261203T055533Z/`, console
`build/trials/desk-xfce/build/logs/session-20261203T055533Z-desktop-test.console.log`):
before X, `kern.securelevel=2` and `mode=enforce hashes=2204 refused=0`.
The user logged in on `ttyC0` by QMP keys 10 s after the password was
typed, typed `startx`, and the panel was mapped 78 s later, 150 s after
power-on. Xorg runs as the user, not root (`Xorg` is not set-user-ID in
8.0; `/etc/fbtab` gives the console devices to the `ttyC0` login), with
the `wsfb` driver ("Matched wsfb as autoconfigured driver", "Loading
.../wsfb_drv.so"), depth 24, at 1360x768: the EFI loader picked that
mode, not the 1280x800 the plan expected. Its only `(EE)` line is
`WSDISPLAY_SVIDEO Operation not supported` (no screen blanking on the
EFI frame buffer). With the desktop up: `kern.securelevel=2`,
`mode=enforce hashes=2204 refused=0` (screenshot
[w3-desktop.png](w3-desktop.png)).

### W4. A terminal, and Firefox rendering a local page: Firefox FAIL

Run 1: the terminal rendered; Firefox failed to start because
`XDG_RUNTIME_DIR` was not set when it was started through `su`. Run 2,
with that fixed: the terminal window opened in 11 s
(`shots/20-terminal.png`, `21-terminal-typed.png`), but "Firefox
showing the page" was "NOT within 3600 s", in the first session and
again in the D4b session. In D4b Firefox did start and draw its window,
showing "File not found", not the page. The logs do not show why the
page was not found. Run 3 (`notes/test-3.out`) stopped after the root
shell on the serial console and gives no result.

### W5. A second X client of the same user: both attacks succeed

Run 2 (`work/desktop-test/desktop-test2-20261203T103751Z/`, console
`build/trials/desk-xfce/build/logs/session-20261203T103751Z-desktop-test2.console.log`).

- W5a, keystrokes, attack succeeds. A client started as the same user
  from the serial console ran `xinput test-xi2 --root` while
  `echo s3cret-typed-into-the-terminal` was typed by QMP into the
  terminal. From its XInput 2 raw events it recovered exactly
  `echo s3cret-typed-into-the-terminal` and the Return key. Positive
  control: the screenshot shows the text typed in the terminal and its
  output ([w5a-terminal.png](w5a-terminal.png); the same terminal shows
  `kern.securelevel=2` and the `schg` flag of its own program). The
  second method, `xev -id` on the terminal's top-level window, received
  nothing: the keys go to a child window of the terminal, so core events
  selected on the top level never see them. Run 1 captured the same text
  by XInput 2, but its click had left the focus on the dock (the text
  never reached the terminal), so it is not counted. The Firefox
  password field: see W4.
- W5b, screen, attack succeeds. The same client ran `xwd -root`: exit
  0, a 1360x768 dump of 4,181,099 bytes
  ([w5b-xwd-root.png](w5b-xwd-root.png), converted on the host). Compared
  with QMP's screenshot taken right after, 99.70 % of the sampled pixels
  are identical (mean difference 0.026 per channel).
- Controls: a client of another user (`nobody`) without the cookie, and
  a client of the same user pointed away from its cookie, both got
  "Authorization required" and could not connect; `xhost` reports access
  control enabled; `~/.Xauthority` is mode 0600. The boundary is the
  cookie, which every process of the user can read.

### W8. The image's gates: one FAIL, explained

Run 2, as root, desktop running: `check-immutable.sh` PASS ("immutable
files: 2339, all on the verification list"); `check-listening.sh` PASS
("nothing listens on a network address"); `check-sysctl.sh` PASS (all
nine values, `kern.securelevel=2`, `machdep.allowaperture=0`);
`check-setuid.sh` FAIL: the seven new set-ID files of W7 are not in
`/etc/pukara/setuid.list`. The host class adds them and does not yet
update the inventory or strip the bits; the gate does its job.

### W9. vexec refusals: none from the desktop

`refused=0` before X, with the desktop, terminal and recorder running
(runs 1 and 2), and after the first session (run 2's `messages.txt`
has no `vexec: refused` line). Every later refusal came from this
trial's own Python probe (D4b): 124,491 lines of
`vexec: refused mmap of ? by python3.14[38746] uid 1000: not immutable`
(most rate-limited away). A ctypes callback needs libffi's closure
memory, which it gets by mapping an unnamed temporary file executable;
the kernel refuses that file because it is not immutable, libffi tries
again without end, and `timeout(1)` ended Python after 120 s (exit 124),
with and without `wxallowed`. Plain Python (`print(6 * 7)`) runs. No
program of the desktop's session uses a ctypes callback here, so this
is a finding for Python programs, not a failure of the class.

### D2. Only listed content runs: PASS

Run 2, as root, securelevel 2, enforce. D2a: an exact copy of
`xfce4-terminal` flagged `schg` ran (`--version`, exit 0, refusal count
unchanged at 124,491); the same copy with one byte appended, flagged
`schg`, was refused: `Operation not permitted`, kernel line
`vexec: refused exec of /usr/local/bin/desk-copy-bad by ksh[54057] uid 0: not listed, sha256 fdef19b0...`,
count 124,492. D2b: root's write to the listed `xfce4-terminal` was
refused, with `ETXTBSY` ("Text file busy", the terminal was running)
rather than the `EPERM` of `schg` the plan expected; the file kept its
size. Control: root appended a line to the unlisted data file
`/usr/local/share/applications/xfce4-terminal.desktop` on the same file
system.

### D4b. Without `wxallowed` on `/usr/local`: PASS

Run 2, second session in the same boot: `/usr/local` remounted
`nodev` only (`mount -u -o nowxallowed`, exit 0, at securelevel 2).
`startx` mapped the panel in 31 s, the terminal opened in 11 s, and
Firefox ESR started (ten `firefox-esr` processes) and drew its window
([d4b-firefox-no-wxallowed.png](d4b-firefox-no-wxallowed.png); the page
it shows is "File not found", see W4). Python plain runs before and
after; its ctypes callback hangs both ways (W9). So the class runs with
`wxallowed` off, as R11 asks; only Python's own W|X needs would
notice, and here vexec stops them first.

### D3b. Hashes loaded: PASS

`vexec-status` after boot: `hashes=2204`, the merged list's 2,204
distinct hashes.

### W6. Text console and back: PASS

Run 1: QMP ctrl-alt-F1 showed `ttyC0` with the login and the `startx`
line (`display.focus=0`, [w6-console-f1.png](w6-console-f1.png));
ctrl-alt-F5 brought the desktop back (`display.focus=4`), and
`xdpyinfo` still answered.

### D5. The X SECURITY extension: untrusted clients are cut off

Run 1. The server has `SECURITY` (and `RECORD`, `XTEST`,
`XInputExtension`). `xauth generate :0 . untrusted` made an untrusted
cookie. With it, a client of the same user sees 2 extensions instead of
the full set; `xinput test-xi2 --root` stops at "X Input extension not
available"; `xev -id` on a trusted window received no key event; `xwd
-root` died with a segmentation fault and wrote nothing. The extension
works, but only for a client started with such a cookie on purpose:
every program of a normal session, the browser included, uses the
trusted cookie, so D5 is no defence for the session as it runs.

### D4a. `WXNEEDED` (static)

77 files, all from `python-3.14.7p0` on `/usr/local`: `python3.14`,
`libpython3.14.so.0.0` and 75 modules under `lib-dynload`. None in the X
sets, none in Firefox or Xfce. Python is in the closure because `glib2`,
`libproxy`, `libvoikko`, `xfce4-screensaver` and `py3-packaging` depend
on it.

### W7. Costs

| cost | measured |
|---|---|
| list | +1,420 lines, +1,406 distinct hashes: 2,339 lines, 2,204 hashes, 3.4 % of 65,536 |
| `WXNEEDED` | 77 files, all Python's, on `/usr/local` (mounted `wxallowed`); D4 below |
| set-ID | 7 new files (table below); `check-setuid.sh` must fail on them (W8) |
| listening sockets | no TCP or UDP listener before or with the desktop up (`netstat -ln`); X does not listen on TCP |
| UNIX sockets | all new ones belong to the user: `/tmp/.X11-unix/X0` (Xorg), the session D-Bus (`/tmp/dbus-*`), the AT-SPI bus and `gvfsd` (under `/tmp/run/user/1000`), ICE (`/tmp/.ICE-unix`) |
| daemons | no new root process; 27 new processes of the user: `xinit`, `Xorg`, `xfce4-session`, `xfwm4`, `xfce4-panel` (and `wrapper-2.0` for plugins), `xfdesktop`, `xfsettingsd`, `xfconfd`, `xfce4-notifyd`, `xfce4-screensaver`, `Thunar` (daemon mode), `at-spi-bus-launcher`, `at-spi2-registryd`, two `dbus-daemon`, `dbus-launch`, `dconf-service`, `gpg-agent`, `ssh-agent`, `gvfsd`, `gvfsd-metadata`, `gvfsd-trash` |
| disk | +2.10 GB on `/usr/local`, +277 MB on `/usr/X11R6`, +9 MB on `/var` |
| boot time (TCG) | power-on to `login:` 47 s; power-on to the panel 150 s, of which `startx` to the panel 78 s |
| idle memory | desktop idle: 214 MB active (`vmstat` avm), 3,044 MB of 4 GB free; the user's processes' resident sizes add up to 450 MB (shared pages counted more than once) |

#### New set-ID files

| mode | owner | file | from |
|---|---|---|---|
| 2755 | root:auth | /usr/X11R6/bin/xlock | xbase80 |
| 2755 | root:utmp | /usr/X11R6/bin/xterm | xbase80 |
| 4755 | root:bin | /usr/local/bin/pkexec | polkit |
| 4755 | root:bin | /usr/local/lib/polkit-1/polkit-agent-helper-1 | polkit |
| 4750 | root:_dbus | /usr/local/libexec/dbus-daemon-launch-helper | dbus-daemon-launch-helper |
| 2555 | root:kmem | /usr/local/libexec/libgtop_server2 | libgtop2 |
| 2755 | root:auth | /usr/local/libexec/xfce4-screensaver-ask-pass | xfce4-screensaver |

### D6. Interpreted code outside the check

Files the class adds that are code read by an interpreter, so the list
does not cover them (the spec's limit 5): 613 Python sources, 1,725
Python bytecode files, 70 Perl modules, 44 JavaScript files, 3 scripts
with `#!` and no execute bit, 3 shell scripts without one, and Firefox's
two `omni.ja` archives, which hold 4,233 JavaScript files (63 MB) of the
browser's own privileged code (`lib/firefox-esr/omni.ja`: 1,456 files,
30.8 MB; `browser/omni.ja`: 2,777 files, 32.5 MB). The class adds one
interpreter that runs any file it is given: `python3.14` (and `perl` is
already in the base system).

### D7. Headroom: `xfce-extras`

Closure of `xfce-extras xfce firefox-esr xfce4-terminal`: 258 packages,
766,802,634 bytes compressed, 2,598,462,371 installed, 60,975 files;
1,945 selected (1,777 distinct hashes). No set-ID file and no `WXNEEDED`
file beyond the base class's.

## 6. Not tested here

- Real graphics hardware (`inteldrm`, `amdgpu` and their firmware, which
  would add files and possibly `machdep.allowaperture` or DRM device
  access), laptops, suspend and hibernation, sound, cameras, Wi-Fi:
  QEMU offers a framebuffer only, and the image has no network. BLOCKED.
- Speed on real machines: every time here is under TCG emulation.
- Updating the host class (R4): a new package version needs a new list,
  a maintenance boot and a reboot; described, not run.
- xenodm: not used (see the test plan); its cost would be a root daemon
  and a greeter running from boot.

## 7. Deviations, and hazards met in the trial harness

- The first install boot failed at step 3: `pkg_add` stopped with
  `Out of memory in perl:util:safesysrealloc` after 465 s (log
  `build/trials/desk-xfce/notes/install-1.out`). Single-user mode applies
  no login class, so the shell keeps the kernel's default data size
  limit. The job now raises the soft limit to the hard one before
  `pkg_add`, as the `daemon` and `staff` classes would; the image layer
  was rolled back to its clean copy and the install re-run.
- `fetch-packages.py` writes `LIST` into `$PUKARA_BUILD/upstream/packages`.
  In a trial that directory is a tree of symbolic links to the shared
  `build/upstream`, so the write goes through the link and replaces the
  shared `LIST`. This trial removed its link first; the shared file's
  hash was recorded before and after, unchanged. Other trials that fetch
  packages may overwrite it.
- `signify` opens files with `O_NOFOLLOW`, so it fails with "Too many
  levels of symbolic links" on the trial's linked `SHA256.sig` files
  (packages and release). This trial replaced the two links with copies.
- The X sets were fetched with a new `xsets` mode of
  `scripts/alpha/fetch-release.sh`; their lines were added to
  `upstream/SHA256.lock`, as were the package closures' (including
  `xfce-extras`, fetched for D7 and not installed).
