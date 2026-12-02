// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Taking a snapshot: walk the workspace, store the chunks, write the
//! manifest, add one record to the index.
//!
//! The walk goes first and writes nothing. It refuses what cannot be
//! stored (a fifo, a socket, a device, too many entries, a path that is too
//! long) before a single chunk is written. Then the files are read.
//!
//! Symlinks are recorded, never followed. BUT the walk uses path names,
//! because the standard library has no `openat(2)`: if the cell runs while
//! its workspace is walked, it can swap a directory for a symlink between
//! the look and the open, and the open then follows it. The checks below
//! (same device and inode before and after the open) catch a swap of the
//! last part of a path only. See the README.

use crate::limits::{Options, CHUNK_SIZE, MAX_LABEL_LEN};
use crate::manifest::{self, Entry};
use crate::store::{sync_dir, Object, Put, Store};
use crate::{Error, Kind, Result};
use pukara_common::hex;
use pukara_common::journal::{Journal, JournalError};
use pukara_common::sha256;
use std::collections::BTreeSet;
use std::ffi::OsString;
use std::fs::{self, File, Metadata};
use std::io::{self, Read};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::fs::{FileTypeExt, MetadataExt};
use std::path::{Path, PathBuf};

/// What one `take` did.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct TakeReport {
    /// SHA-256 of the manifest: the name of the snapshot.
    pub id: [u8; 32],
    pub files: u64,
    pub dirs: u64,
    pub links: u64,
    pub bytes: u64,
    /// Chunks the manifest names, repeats included.
    pub chunks: u64,
    /// Chunks written by this run, those of abandoned reads included.
    pub new_chunks: u64,
    /// Chunks found with a wrong size and written again.
    pub repaired: u64,
}

impl TakeReport {
    pub fn id_hex(&self) -> String {
        hex(&self.id)
    }
}

/// A snapshot that is ready to run: arguments checked, the cell's store
/// directories made. Between `prepare` and `run` the caller confines the
/// process to `workspace()` and `store_dir()`.
pub struct Take {
    store: Store,
    workspace: PathBuf,
    label: String,
    options: Options,
}

/// The real path of `path`, which may itself not exist yet if its parent
/// does (a store that the first snapshot is about to make).
fn canonical(path: &Path) -> Result<PathBuf> {
    match fs::canonicalize(path) {
        Ok(real) => Ok(real),
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            let name = path.file_name().ok_or_else(|| Error::io("resolve", path, e))?;
            let parent = match path.parent() {
                Some(parent) if !parent.as_os_str().is_empty() => parent,
                _ => Path::new("."),
            };
            let parent = fs::canonicalize(parent).map_err(|e| Error::io("resolve", parent, e))?;
            Ok(parent.join(name))
        }
        Err(e) => Err(Error::io("resolve", path, e)),
    }
}

pub fn prepare(store_root: &Path, cell: &str, workspace: &Path, label: &str, options: &Options) -> Result<Take> {
    let store = Store::locate(store_root, cell)?;
    if label.is_empty() || label.len() > MAX_LABEL_LEN {
        return Err(Error::new(Kind::Usage, format!("the label must be 1 to {MAX_LABEL_LEN} bytes long")));
    }
    let meta = fs::symlink_metadata(workspace).map_err(|e| Error::io("look at the workspace", workspace, e))?;
    if !meta.is_dir() {
        return Err(Error::new(
            Kind::Refused,
            format!("the workspace {workspace:?} is not a directory (a symlink is not followed)"),
        ));
    }
    // The store is outside every cell's reach (decision P). A store inside
    // the workspace could be written by the cell; a workspace that holds the
    // store would be a snapshot of itself. Checked before anything is made.
    let (inner, outer) = (canonical(workspace)?, canonical(store_root)?);
    if inner.starts_with(&outer) || outer.starts_with(&inner) {
        return Err(Error::new(Kind::Refused, "the workspace and the store must not contain one another"));
    }
    store.create()?;
    Ok(Take { store, workspace: workspace.to_path_buf(), label: label.to_string(), options: options.clone() })
}

/// `prepare` and `run` in one step, without confinement in between.
pub fn take(store_root: &Path, cell: &str, workspace: &Path, label: &str, options: &Options) -> Result<TakeReport> {
    prepare(store_root, cell, workspace, label, options)?.run()
}

enum Planned {
    Dir { mode: u32 },
    File,
    Link { target: Vec<u8> },
}

struct Item {
    /// Path below the workspace, `/` between the parts.
    rel: Vec<u8>,
    abs: PathBuf,
    what: Planned,
}

fn cap(what: &str, path: &Path) -> Error {
    Error::new(Kind::Cap, format!("{what}: {path:?}"))
}

fn special_name(meta: &Metadata) -> &'static str {
    let kind = meta.file_type();
    if kind.is_fifo() {
        "a fifo"
    } else if kind.is_socket() {
        "a socket"
    } else if kind.is_block_device() {
        "a block device"
    } else if kind.is_char_device() {
        "a character device"
    } else {
        "a special file"
    }
}

struct Walk<'a> {
    options: &'a Options,
    /// Device of the workspace: the walk does not cross into another file
    /// system.
    device: u64,
    items: Vec<Item>,
    bytes: u64,
}

impl Walk<'_> {
    fn dir(&mut self, abs: &Path, rel: &[u8], depth: usize) -> Result<()> {
        let mut names: Vec<OsString> = Vec::new();
        for entry in fs::read_dir(abs).map_err(|e| Error::io("list", abs, e))? {
            names.push(entry.map_err(|e| Error::io("list", abs, e))?.file_name());
        }
        // Sorted by bytes, so that the same tree gives the same manifest.
        names.sort();
        for name in names {
            let child_abs = abs.join(&name);
            let mut child_rel = rel.to_vec();
            if !child_rel.is_empty() {
                child_rel.push(b'/');
            }
            child_rel.extend_from_slice(name.as_bytes());
            if child_rel.len() > self.options.max_path_len {
                return Err(cap(&format!("path longer than {} bytes", self.options.max_path_len), &child_abs));
            }
            if self.items.len() as u64 >= self.options.max_entries {
                let what = format!("more than {} entries in the workspace, reached at", self.options.max_entries);
                return Err(cap(&what, &child_abs));
            }
            let meta = fs::symlink_metadata(&child_abs).map_err(|e| Error::io("look at", &child_abs, e))?;
            let kind = meta.file_type();
            if kind.is_symlink() {
                let target = fs::read_link(&child_abs).map_err(|e| Error::io("read the symlink", &child_abs, e))?;
                let target = target.into_os_string().into_vec();
                if target.is_empty() || target.len() > self.options.max_link_target {
                    let what = format!("symlink target empty or longer than {} bytes", self.options.max_link_target);
                    return Err(cap(&what, &child_abs));
                }
                self.items.push(Item { rel: child_rel, abs: child_abs, what: Planned::Link { target } });
            } else if kind.is_dir() {
                if meta.dev() != self.device {
                    return Err(Error::new(
                        Kind::Refused,
                        format!("{child_abs:?} is on another file system; a snapshot does not cross a mount point"),
                    ));
                }
                if depth >= self.options.max_depth {
                    return Err(cap(&format!("directories nested deeper than {}", self.options.max_depth), &child_abs));
                }
                let what = Planned::Dir { mode: meta.mode() & 0o777 };
                self.items.push(Item { rel: child_rel.clone(), abs: child_abs.clone(), what });
                self.dir(&child_abs, &child_rel, depth + 1)?;
            } else if kind.is_file() {
                if meta.len() > self.options.max_file_size {
                    return Err(cap(&format!("file larger than {} bytes", self.options.max_file_size), &child_abs));
                }
                self.bytes = self.bytes.saturating_add(meta.len());
                if self.bytes > self.options.max_total_bytes {
                    let what = format!("more than {} bytes in the workspace, reached at", self.options.max_total_bytes);
                    return Err(cap(&what, &child_abs));
                }
                self.items.push(Item { rel: child_rel, abs: child_abs, what: Planned::File });
            } else {
                return Err(Error::new(
                    Kind::Special,
                    format!(
                        "{child_abs:?} is {}; only regular files, directories and symlinks can be stored",
                        special_name(&meta)
                    ),
                ));
            }
        }
        Ok(())
    }
}

/// What identifies one state of a file, as far as stat can tell.
#[derive(PartialEq, Eq)]
struct Stamp {
    dev: u64,
    ino: u64,
    size: u64,
    mtime: (i64, i64),
    /// Changes with every write and cannot be set back by the file's owner,
    /// unlike mtime.
    ctime: (i64, i64),
}

fn stamp(meta: &Metadata) -> Stamp {
    Stamp {
        dev: meta.dev(),
        ino: meta.ino(),
        size: meta.len(),
        mtime: (meta.mtime(), meta.mtime_nsec()),
        ctime: (meta.ctime(), meta.ctime_nsec()),
    }
}

struct FileRead {
    mode: u32,
    size: u64,
    mtime: i64,
    chunks: Vec<[u8; 32]>,
}

/// Fills `buffer` from `file`; less than full means the end of the file.
fn read_chunk(file: &mut File, buffer: &mut [u8]) -> io::Result<usize> {
    let mut filled = 0;
    while filled < buffer.len() {
        match file.read(&mut buffer[filled..]) {
            Ok(0) => break,
            Ok(n) => filled += n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            Err(e) => return Err(e),
        }
    }
    Ok(filled)
}

/// One attempt at reading a file. `Ok(None)`: it changed under the reader.
fn read_once(
    store: &Store,
    path: &Path,
    options: &Options,
    touched: &mut BTreeSet<PathBuf>,
    report: &mut TakeReport,
) -> Result<Option<FileRead>> {
    let before = match fs::symlink_metadata(path) {
        Ok(meta) => meta,
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            return Err(Error::new(
                Kind::Changed,
                format!("{path:?} vanished while the snapshot was taken; no snapshot was taken"),
            ));
        }
        Err(e) => return Err(Error::io("look at", path, e)),
    };
    if !before.is_file() {
        return Ok(None);
    }
    let mut file = File::open(path).map_err(|e| Error::io("open", path, e))?;
    let opened = file.metadata().map_err(|e| Error::io("look at", path, e))?;
    // What was opened is what was looked at: not a symlink, a fifo or
    // another file put in its place in between.
    if !opened.is_file() || stamp(&opened) != stamp(&before) {
        return Ok(None);
    }
    if opened.len() > options.max_file_size {
        return Err(cap(&format!("file larger than {} bytes", options.max_file_size), path));
    }
    #[cfg(test)]
    if let Some(hook) = options.on_open {
        hook(path);
    }

    let mut chunks = Vec::new();
    let mut buffer = vec![0u8; CHUNK_SIZE];
    let mut size: u64 = 0;
    loop {
        let n = read_chunk(&mut file, &mut buffer).map_err(|e| Error::io("read", path, e))?;
        if n == 0 {
            break;
        }
        size += n as u64;
        if size > opened.len() {
            return Ok(None); // it grew
        }
        let hash = sha256::digest(&buffer[..n]);
        match store.put(Object::Chunk, &hash, &buffer[..n], touched)? {
            Put::New => report.new_chunks += 1,
            Put::Repaired => report.repaired += 1,
            Put::Present => {}
        }
        chunks.push(hash);
        if n < buffer.len() {
            break;
        }
    }
    let after = file.metadata().map_err(|e| Error::io("look at", path, e))?;
    if size != opened.len() || stamp(&after) != stamp(&opened) {
        return Ok(None);
    }
    Ok(Some(FileRead { mode: opened.mode() & 0o777, size, mtime: opened.mtime(), chunks }))
}

fn read_file(
    store: &Store,
    path: &Path,
    options: &Options,
    touched: &mut BTreeSet<PathBuf>,
    report: &mut TakeReport,
) -> Result<FileRead> {
    for _ in 0..=options.read_retries {
        if let Some(read) = read_once(store, path, options, touched, report)? {
            return Ok(read);
        }
    }
    Err(Error::new(
        Kind::Changed,
        format!(
            "{path:?} kept changing while it was read ({} tries); no snapshot was taken",
            options.read_retries + 1
        ),
    ))
}

/// Appends the record of one snapshot to the index.
pub(crate) fn record_snapshot(index: &mut Journal, label: &str, report: &TakeReport) -> Result<()> {
    let id = report.id_hex();
    index
        .append(
            "snapshot",
            &[
                ("id", &id),
                ("label", label),
                // The id is the hash of the manifest; it is written out
                // under both names so that neither has to be guessed.
                ("manifest", &id),
                ("files", &report.files.to_string()),
                ("dirs", &report.dirs.to_string()),
                ("links", &report.links.to_string()),
                ("bytes", &report.bytes.to_string()),
                ("chunks", &report.chunks.to_string()),
                ("new_chunks", &report.new_chunks.to_string()),
            ],
        )
        .map(|_| ())
        .map_err(|e| Error::new(Kind::Io, format!("index: {e}")))
}

impl Take {
    pub fn workspace(&self) -> &Path {
        &self.workspace
    }

    /// `STORE/CELL`.
    pub fn store_dir(&self) -> &Path {
        self.store.dir()
    }

    pub fn run(self) -> Result<TakeReport> {
        let options = &self.options;
        // Opening the index verifies its chain and takes its lock: one
        // snapshot of a cell at a time.
        let (mut index, _) = Journal::open(&self.store.index_path()).map_err(|e| {
            // Anything that is neither the lock nor the system is a journal
            // that does not verify.
            let kind = match e {
                JournalError::Locked => Kind::Refused,
                JournalError::Io(_) => Kind::Io,
                _ => Kind::Corrupt,
            };
            Error::new(kind, format!("index of cell {:?}: {e}", self.store.cell()))
        })?;

        let workspace = &self.workspace;
        let root = fs::symlink_metadata(workspace).map_err(|e| Error::io("look at the workspace", workspace, e))?;
        if !root.is_dir() {
            return Err(Error::new(Kind::Changed, format!("the workspace {workspace:?} is no longer a directory")));
        }
        let mut walk = Walk { options, device: root.dev(), items: Vec::new(), bytes: 0 };
        walk.dir(&self.workspace, b"", 0)?;

        let mut report = TakeReport::default();
        let mut touched = BTreeSet::new();
        let mut entries = Vec::with_capacity(walk.items.len());
        for item in walk.items {
            match item.what {
                Planned::Dir { mode } => {
                    report.dirs += 1;
                    entries.push(Entry::Dir { path: item.rel, mode });
                }
                Planned::Link { target } => {
                    report.links += 1;
                    entries.push(Entry::Link { path: item.rel, target });
                }
                Planned::File => {
                    let read = read_file(&self.store, &item.abs, options, &mut touched, &mut report)?;
                    report.files += 1;
                    report.chunks += read.chunks.len() as u64;
                    report.bytes = report.bytes.saturating_add(read.size);
                    // Again, with what was really read: files can have grown
                    // since the walk.
                    if report.bytes > options.max_total_bytes {
                        let what = format!("more than {} bytes in the workspace, reached at", options.max_total_bytes);
                        return Err(cap(&what, &item.abs));
                    }
                    entries.push(Entry::File {
                        path: item.rel,
                        mode: read.mode,
                        size: read.size,
                        mtime: read.mtime,
                        chunks: read.chunks,
                    });
                }
            }
        }

        let text = manifest::encode(&entries);
        if text.len() > options.max_manifest_bytes {
            return Err(Error::new(
                Kind::Cap,
                format!("the manifest would be larger than {} bytes", options.max_manifest_bytes),
            ));
        }
        report.id = sha256::digest(text.as_bytes());
        self.store.put(Object::Manifest, &report.id, text.as_bytes(), &mut touched)?;
        // Every name is on disk before the index says the snapshot exists.
        for dir in &touched {
            sync_dir(dir)?;
        }
        record_snapshot(&mut index, &self.label, &report)?;
        Ok(report)
    }
}
