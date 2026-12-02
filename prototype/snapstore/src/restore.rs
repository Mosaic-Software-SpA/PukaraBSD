// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Reading snapshots back: `verify` and `restore`.
//!
//! Restore treats the manifest as hostile. It was made from a tree that an
//! agent controlled, and it tells this program which paths to create. So:
//!
//! - the snapshot must be one that the index names;
//! - the manifest is hashed again and parsed in full before anything is
//!   written (`manifest::parse` holds the rules: relative paths, no `..`,
//!   every parent a directory declared before, no path twice);
//! - the target is a directory that is new or empty;
//! - every file and directory is created, never opened if it exists
//!   (`create_new`, `mkdir`), below a parent that is looked at again, right
//!   before, and must be a real directory, not a symlink;
//! - every chunk is hashed again as it is read;
//! - modes are set after the content, through the open file, and hold
//!   permission bits only.

use crate::limits::{Options, CHUNK_SIZE};
use crate::manifest::{self, Entry};
use crate::store::{Object, Store};
use crate::{Error, Kind, Result};
use pukara_common::{hex, unhex32};
use std::collections::HashMap;
use std::ffi::OsStr;
use std::fs::{self, DirBuilder, File, OpenOptions, Permissions};
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{symlink, DirBuilderExt, MetadataExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn parse_id(id: &str) -> Result<[u8; 32]> {
    unhex32(id).ok_or_else(|| Error::new(Kind::Usage, "a snapshot id is 64 lower-case hexadecimal digits"))
}

/// Loads the manifest of a snapshot that the index names, hashed again and
/// parsed with every rule checked.
pub fn load_manifest(store: &Store, id: &[u8; 32], options: &Options) -> Result<Vec<Entry>> {
    if !store.snapshots()?.iter().any(|snapshot| &snapshot.id == id) {
        return Err(Error::new(
            Kind::NotFound,
            format!("the index of cell {:?} names no snapshot {}", store.cell(), hex(id)),
        ));
    }
    let raw = store.read_verified(Object::Manifest, id, options.max_manifest_bytes)?;
    manifest::parse(&raw, options)
}

/// Length that chunk `index` of `count` must have in a file of `size` bytes.
fn chunk_len(size: u64, count: usize, index: usize) -> usize {
    if index + 1 < count {
        CHUNK_SIZE
    } else {
        (size - (count as u64 - 1) * CHUNK_SIZE as u64) as usize
    }
}

fn read_chunk(store: &Store, hash: &[u8; 32], expect: usize) -> Result<Vec<u8>> {
    let data = store.read_verified(Object::Chunk, hash, CHUNK_SIZE)?;
    if data.len() != expect {
        return Err(Error::new(
            Kind::Manifest,
            format!("chunk {} is {} bytes long where the manifest needs {}", hex(hash), data.len(), expect),
        ));
    }
    Ok(data)
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct VerifyReport {
    pub files: u64,
    pub dirs: u64,
    pub links: u64,
    pub bytes: u64,
    /// Different chunks that were read and hashed.
    pub chunks: u64,
}

/// Checks the chain of the index, that it names the snapshot, the hash of
/// the manifest, every rule of the manifest, and the hash and length of
/// every chunk the manifest names.
pub fn verify(store_root: &Path, cell: &str, id: &str, options: &Options) -> Result<VerifyReport> {
    let store = Store::locate(store_root, cell)?;
    let id = parse_id(id)?;
    let entries = load_manifest(&store, &id, options)?;
    let mut report = VerifyReport::default();
    // The length each chunk was found to have; a chunk is read once.
    let mut checked: HashMap<[u8; 32], usize> = HashMap::new();
    for entry in &entries {
        match entry {
            Entry::Dir { .. } => report.dirs += 1,
            Entry::Link { .. } => report.links += 1,
            Entry::File { size, chunks, .. } => {
                report.files += 1;
                report.bytes += size;
                for (index, hash) in chunks.iter().enumerate() {
                    let expect = chunk_len(*size, chunks.len(), index);
                    let found = match checked.get(hash) {
                        Some(len) => *len,
                        None => {
                            let len = store.read_verified(Object::Chunk, hash, CHUNK_SIZE)?.len();
                            checked.insert(*hash, len);
                            len
                        }
                    };
                    if found != expect {
                        return Err(Error::new(
                            Kind::Manifest,
                            format!("chunk {} is {found} bytes long where the manifest needs {expect}", hex(hash)),
                        ));
                    }
                }
            }
        }
    }
    report.chunks = checked.len() as u64;
    Ok(report)
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct RestoreReport {
    pub files: u64,
    pub dirs: u64,
    pub links: u64,
    pub bytes: u64,
}

/// A restore that is ready to run: arguments checked, the target directory
/// there and empty. Between `prepare` and `run` the caller confines the
/// process to `store_dir()` and `target()`.
pub struct Restore {
    store: Store,
    id: [u8; 32],
    target: PathBuf,
    /// The target was made by `prepare` and is removed again if the
    /// snapshot is refused before anything was written into it.
    created: bool,
    options: Options,
}

pub fn prepare(store_root: &Path, cell: &str, id: &str, target: &Path, options: &Options) -> Result<Restore> {
    let store = Store::locate(store_root, cell)?;
    let id = parse_id(id)?;
    if !store.exists() {
        return Err(Error::new(Kind::NotFound, format!("cell {cell:?} has no snapshots in this store")));
    }
    let created = match fs::symlink_metadata(target) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            DirBuilder::new().mode(0o700).create(target).map_err(|e| Error::io("create the target", target, e))?;
            true
        }
        Err(e) => return Err(Error::io("look at the target", target, e)),
        Ok(meta) if meta.is_dir() => {
            let mut listing = fs::read_dir(target).map_err(|e| Error::io("list the target", target, e))?;
            if listing.next().is_some() {
                return Err(Error::new(
                    Kind::Refused,
                    format!("the target {target:?} is not empty; nothing is ever overwritten"),
                ));
            }
            false
        }
        Ok(_) => {
            return Err(Error::new(
                Kind::Refused,
                format!("the target {target:?} exists and is not a directory (a symlink is not followed)"),
            ));
        }
    };
    Ok(Restore { store, id, target: target.to_path_buf(), created, options: options.clone() })
}

/// `prepare` and `run` in one step, without confinement in between.
pub fn restore(store_root: &Path, cell: &str, id: &str, target: &Path, options: &Options) -> Result<RestoreReport> {
    prepare(store_root, cell, id, target, options)?.run()
}

/// The parent of a path that is about to be created must be a directory
/// itself, not a symlink to one. `manifest::parse` has made sure that no
/// entry names a parent that the manifest declares as a symlink; this looks
/// at what is really on disk, right before the create.
pub(crate) fn check_parent(path: &Path) -> Result<()> {
    let parent = path.parent().ok_or_else(|| Error::new(Kind::Refused, format!("{path:?} has no parent")))?;
    match fs::symlink_metadata(parent) {
        Ok(meta) if meta.is_dir() => Ok(()),
        Ok(_) => Err(Error::new(
            Kind::Refused,
            format!("{parent:?} is not a directory (a symlink?); nothing is written through it"),
        )),
        Err(e) => Err(Error::io("look at", parent, e)),
    }
}

fn mtime_of(seconds: i64) -> Option<SystemTime> {
    if seconds >= 0 {
        UNIX_EPOCH.checked_add(Duration::from_secs(seconds as u64))
    } else {
        UNIX_EPOCH.checked_sub(Duration::from_secs(seconds.unsigned_abs()))
    }
}

/// Sets the mode of a directory this run created, through an open
/// descriptor that is checked to be that directory: `chmod` on a path would
/// follow a symlink put there in the meantime.
fn set_dir_mode(path: &Path, mode: u32) -> Result<()> {
    let before = fs::symlink_metadata(path).map_err(|e| Error::io("look at", path, e))?;
    let dir = File::open(path).map_err(|e| Error::io("open", path, e))?;
    let opened = dir.metadata().map_err(|e| Error::io("look at", path, e))?;
    if !before.is_dir() || !opened.is_dir() || before.dev() != opened.dev() || before.ino() != opened.ino() {
        return Err(Error::new(Kind::Refused, format!("{path:?} is no longer the directory that was restored")));
    }
    dir.set_permissions(Permissions::from_mode(mode & 0o777)).map_err(|e| Error::io("set the mode of", path, e))
}

impl Restore {
    pub fn target(&self) -> &Path {
        &self.target
    }

    /// `STORE/CELL`.
    pub fn store_dir(&self) -> &Path {
        self.store.dir()
    }

    pub fn run(self) -> Result<RestoreReport> {
        let entries = match load_manifest(&self.store, &self.id, &self.options) {
            Ok(entries) => entries,
            Err(e) => {
                // Nothing was written. Leave no empty directory behind.
                if self.created {
                    let _ = fs::remove_dir(&self.target);
                }
                return Err(e);
            }
        };
        self.write(&entries).map_err(|e| {
            Error::new(e.kind, format!("{}; the restore stopped and {:?} is INCOMPLETE", e.message, self.target))
        })
    }

    fn write(&self, entries: &[Entry]) -> Result<RestoreReport> {
        let mut report = RestoreReport::default();
        let mut dirs: Vec<(PathBuf, u32)> = Vec::new();
        for entry in entries {
            // `parse` checked the path: relative, no '.', no '..'.
            let path = self.target.join(OsStr::from_bytes(entry.path()));
            check_parent(&path)?;
            match entry {
                Entry::Dir { mode, .. } => {
                    // Fails if anything is there already. Open to the owner
                    // only until its content is in place.
                    DirBuilder::new()
                        .mode(0o700)
                        .create(&path)
                        .map_err(|e| Error::io("create the directory", &path, e))?;
                    dirs.push((path, *mode));
                    report.dirs += 1;
                }
                Entry::Link { target, .. } => {
                    // Created as a symlink and never followed: `parse` let
                    // no entry name it as a parent.
                    symlink(OsStr::from_bytes(target), &path).map_err(|e| Error::io("create the symlink", &path, e))?;
                    report.links += 1;
                }
                Entry::File { mode, size, mtime, chunks, .. } => {
                    let mut file = OpenOptions::new()
                        .write(true)
                        .create_new(true)
                        .mode(0o600)
                        .open(&path)
                        .map_err(|e| Error::io("create", &path, e))?;
                    for (index, hash) in chunks.iter().enumerate() {
                        let data = read_chunk(&self.store, hash, chunk_len(*size, chunks.len(), index))?;
                        file.write_all(&data).map_err(|e| Error::io("write", &path, e))?;
                    }
                    if let Some(time) = mtime_of(*mtime) {
                        file.set_modified(time).map_err(|e| Error::io("set the time of", &path, e))?;
                    }
                    // Mode last, and through the descriptor.
                    file.set_permissions(Permissions::from_mode(mode & 0o777))
                        .map_err(|e| Error::io("set the mode of", &path, e))?;
                    file.sync_all().map_err(|e| Error::io("sync", &path, e))?;
                    report.files += 1;
                    report.bytes += size;
                }
            }
        }
        // Deepest first: a directory without write permission can only get
        // its mode once everything below it exists.
        for (path, mode) in dirs.iter().rev() {
            set_dir_mode(path, *mode)?;
        }
        Ok(report)
    }
}
