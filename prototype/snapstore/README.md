# pukara-snap: a chunk store for workspace snapshots

**PROTOTYPE of the alpha pass. Not to be merged as it is.** See [the rules for prototype code](../README.md). It tries decision P of [plan 07](../../docs/plans/07-filesystems.md) (snapshots as a content-addressed chunk store, kept outside every cell) with the first option of finding 27 of the [second audit](../../docs/plans/second-audit.md) (chunks are shared within one cell only). It is a command, not the daemon that decision P describes.

## What it does

- `take` walks a workspace and stores it as a snapshot: every regular file is cut into chunks of 64 KiB, and each chunk is stored once under its SHA-256. A manifest lists the tree. The SHA-256 of the manifest is the snapshot's id.
- The same tree gives the same id. A second snapshot of an unchanged tree adds no chunk; a changed file adds only its changed chunks.
- `restore` writes a snapshot into a new or empty directory and treats what the store says as hostile: it creates, never overwrites, and never writes through a symlink.
- `verify` hashes a snapshot's manifest and every chunk again. `check` verifies the chain of the index. `list` prints the snapshots.

## Usage

```
pukara-snap --store DIR take CELL WORKSPACE-DIR LABEL
pukara-snap --store DIR list CELL
pukara-snap --store DIR verify CELL SNAPSHOT-ID
pukara-snap --store DIR restore CELL SNAPSHOT-ID TARGET-DIR
pukara-snap --store DIR check CELL
```

`--store DIR` comes first. Everything behind the command is taken as it is, so a name may start with `-`. `CELL` is at most 32 characters from `a-z`, `0-9`, `-` and `_`. `LABEL` is 1 to 128 bytes of any text. `take` prints `snapshot ID` on its first line. Each command says on stderr whether it is confined.

Exit status: 0 success, 1 failure, 2 wrong usage.

## The store on disk

```
DIR/CELL/chunks/ab/<sha256>      one chunk, at most 64 KiB, mode 0400
DIR/CELL/manifests/ab/<sha256>   the manifest of one snapshot, mode 0400
DIR/CELL/index                   a pukara_common journal: one record per snapshot
```

`ab` is the first two digits of the hash. Directories are mode 0700.

**Nothing is shared between cells.** The same bytes in two cells are two files in two directories. A cell cannot learn from the store, or from how long a snapshot takes, that another cell holds some data. The price is that identical data in two cells is stored twice.

**Manifests are kept apart from chunks.** A chunk is whatever a cell wrote into a file. If manifests lived among the chunks, a cell could write the text of a manifest into a file, have it stored under its hash, and then name that hash as a snapshot to restore. For the same reason a snapshot is only what the index names.

An object is written under a temporary name in its own directory, synced, and renamed, so its final name never holds half an object. Directories with new names are synced before the index record is written. An object that is already there is not believed on its name: if its size is wrong it is written again (the report counts it as repaired). Its content is not hashed again by `take`; that is what `verify` is for.

## The manifest

Text, one entry per line, in the order of a walk that sorts each directory by the bytes of its names:

```
pukara-snap-manifest 1
f 644 65537 1700000000 big 3b1f...,9c2e...
f 600 0 1700000000 empty -
l link src/main%20file.rs
d 750 src
f 640 13 1700000000 src/main%20file.rs 5d0a...
```

- `d MODE PATH`: a directory.
- `f MODE SIZE MTIME PATH HASHES`: a regular file. `HASHES` is the SHA-256 of each chunk, in order, with commas between; `-` for an empty file.
- `l PATH TARGET`: a symlink and the text it points to. The target is recorded, never followed.
- `MODE` is the permission bits in octal (at most `777`). The setuid, setgid and sticky bits are not recorded, so they cannot be restored. `MTIME` is in whole seconds. Owner and group are not recorded.
- `PATH` is relative to the workspace, with `/` between its parts. `PATH` and `TARGET` are escaped as `pukara_common::journal::escape` does (percent-encoding of everything outside a small safe set), so a name can hold spaces, newlines or any other byte. `journal::escape` takes text only; for a name that is not UTF-8 the same encoding is applied to the bytes by a local function.
- An entry comes after the directory that holds it. The workspace directory itself has no entry: its own mode is not recorded.
- Hard links are not recorded. Two names of one file become two files with the same content (stored once in the chunks).

Nothing about the moment of the snapshot is in the manifest: that is what makes the id depend on the tree alone. Plan 07 says a manifest is "chained to the previous manifest"; here that chain is the index instead.

## The index

One `snapshot` record per `take`, in a hash-chained journal. Its fields: `id`, `label`, `manifest` (the hash of the manifest, which is the id again), `files`, `dirs`, `links`, `bytes`, `chunks`, `new_chunks`. The time is the journal's own time column. `take` holds the journal's lock from start to end, so two snapshots of one cell cannot run at once.

## Rules of `take`

- The walk does not follow symlinks, does not cross into another file system, and writes nothing. It ends before the first chunk is stored, so a tree that the walk refuses adds no chunk and no record.
- A fifo, socket or device makes the snapshot fail, with the path in the message.
- The workspace and the store must not contain one another.
- A file is looked at before it is opened and again through the open descriptor; if what was opened is not what was looked at, or if size, mtime or ctime differ after the read, the file is read again, up to three more times. Then the snapshot fails, with the path. **This is best effort.** Two writes inside one tick of the file system's clock that leave the size unchanged are not seen, and files are read one after another, so the snapshot is not one moment in time. A real implementation needs the cell stopped, or a snapshot made by the file system.
- A failed or repeated read can leave chunks in the store that no manifest names.

## Rules of `restore`

- The snapshot must be named by the index, and the index must verify.
- The manifest is hashed again and parsed in full before anything is written. A manifest is refused if any path is absolute, has an empty part, `.` or `..`, or a NUL; if an entry's parent is not a directory declared earlier in the same manifest (so nothing can be placed below a symlink or a file); if a path occurs twice; if a mode has bits above `777`; if the number of chunks does not fit the size; or if a cap is exceeded.
- `TARGET-DIR` must not exist, or must be an empty directory. A symlink there is not followed. If the manifest is refused, an empty target that `restore` made is removed again.
- Files and directories are created with "fail if it exists". Right before each create, the parent on disk is checked to be a directory and not a symlink.
- Every chunk is hashed again as it is read, and its length must be the one the manifest implies. A mismatch stops the restore; the message says that the target is incomplete. What was written so far stays.
- Modes are set after the content, through the open descriptor: files right after their last byte, directories at the end, deepest first.
- File times are set to the recorded second. Directory times are not restored.
- A target that `restore` creates has mode 0700.

## Hard caps

All in `src/limits.rs` (suggestion S5), with a message that names the path: 1,000,000 entries per snapshot; paths of 1024 bytes; 128 levels of directories; 4 GiB per file; 64 GiB per snapshot; symlink targets of 1024 bytes; manifests of 256 MiB; labels of 128 bytes. The same caps apply when a snapshot is read back.

## Confinement

After the arguments are checked and the paths exist:

- `take` unveils the workspace `"r"` and `DIR/CELL` `"rwc"`, locks, and pledges `"stdio rpath wpath cpath flock"`.
- `restore` unveils `DIR/CELL` `"r"` and the target `"rwc"`, locks, and pledges `"stdio rpath wpath cpath fattr"`. The target is created before the call, so that its parent need not be opened up.
- `list`, `verify` and `check` unveil `DIR/CELL` `"r"` and pledge `"stdio rpath"`.

Only the one cell's part of the store is unveiled. The strings are in one constant, `limits::CONFINEMENT`. If confinement exists and fails, the command stops.

It was written from the manual pages. On 2026-12-02 it ran on OpenBSD 8.0 (amd64, the emulated builder guest, `scripts/alpha/build-userland.sh`): `tests/cli.rs` and `smoke.sh` run every command confined, with no pledge or unveil violation. That shows the promises and paths are enough for those runs, not that each is needed. On every other system the calls do nothing, and the program says so: `confinement: NOT confined (pledge and unveil exist only on OpenBSD)`.

## Tests

`cargo test` runs 19 tests inside the crate: the round trip of a varied tree, determinism, sharing inside a cell and none across cells, a damaged store, hand-written hostile manifests, the target rules, a fifo, the setuid bits, the caps, files that change while they are read, the index, symlinks, hard links, arguments and the exact text of a manifest. Hostile manifests are planted by a helper that exists in test builds only. One more test, `tests/cli.rs`, runs the command line through the built binary, one process per command: on OpenBSD each command confines itself, and inside the test process it would confine the test harness too. `sh smoke.sh target/release/pukara-snap` runs the built binary from a shell. Neither needs root.

## What this prototype does not do

- **No daemon.** Decision P describes a snapshot daemon outside every cell. This is a command that somebody runs. There is no timer, no snapshot before a cross-boundary operation, and no broker operation that calls it.
- **No kernel flags on chunks.** Chunks and manifests are files with mode 0400. They do not carry the append-only or immutable flag, so whoever can write the store directory can replace them.
- **No pruning.** Nothing is ever removed: not old snapshots, not chunks that no manifest names, not temporary files left by a crash.
- **No quota accounting.** The store's size is not counted against the cell, and a full store is not handled: `take` fails with the system's error. Finding 27 asks that a cell whose store is full be refused further cross-boundary operations; nothing here does that.
- **Fixed-size chunks.** No content-defined chunking: one byte inserted at the start of a file changes every chunk after it.
- **No compression.** Decision P says chunks are compressed; the standard library has no compressor.
- **Best-effort consistency.** See the rules of `take`: a snapshot of a running cell is not one moment in time, and some changes during a read are not seen.
- **The walk can be led out of the workspace by a cell that runs during it.** The standard library has no `openat`, so files are opened by path. A cell can swap a directory for a symlink between the walk and the open, and the open follows it; the bytes of a file outside the workspace then end up in the cell's snapshot, where a restore hands them to the cell. The checks made here catch a swap of the last part of a path only. A file swapped for a fifo makes the open wait for ever. On OpenBSD `unveil` should keep such an open inside the workspace and the cell's store (untested); elsewhere nothing does.
- **Restore assumes that nobody else writes the target** while it runs. It is not safe to restore into a directory that a running cell can reach.
- **No encryption.** The store holds the workspace in the clear.
- **No owner, group, extended attributes, file flags, directory times or hard links.** Restored files belong to whoever runs `restore`.
- **The head of the index is not anchored.** Cutting snapshots off the end of the index is not detected (the journal's stated limit; finding 14), and those snapshots then cannot be restored.
- **A whole manifest per snapshot, held in memory.** A change to one file writes a full new manifest of the whole tree.
- **No VM images** (the open question in plan 07).
- **Confinement is untested** (above).
