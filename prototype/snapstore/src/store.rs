// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The store of one cell on disk.
//!
//! ```text
//! STORE/CELL/chunks/ab/<sha256>      one chunk of a file, at most 64 KiB
//! STORE/CELL/manifests/ab/<sha256>   the manifest of one snapshot
//! STORE/CELL/index                   a pukara_common journal, one record per snapshot
//! ```
//!
//! Nothing is shared between cells (second audit, finding 27, option 1):
//! the same bytes in two cells are two files, so no cell can learn from the
//! store what another cell holds.
//!
//! Manifests are kept apart from chunks on purpose. A chunk is whatever the
//! cell wrote into a file; if manifests lived among the chunks, a cell could
//! write the text of a manifest into a file and have it stored under its
//! hash, ready to be named as a snapshot. A snapshot is also only one that
//! the index names.

use crate::limits::MAX_CELL_NAME;
use crate::{Error, Kind, Result};
use pukara_common::journal;
use pukara_common::sha256;
use pukara_common::{hex, unhex32};
use std::collections::BTreeSet;
use std::fs::{self, DirBuilder, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Object {
    Chunk,
    Manifest,
}

impl Object {
    fn dir(self) -> &'static str {
        match self {
            Object::Chunk => "chunks",
            Object::Manifest => "manifests",
        }
    }

    fn noun(self) -> &'static str {
        match self {
            Object::Chunk => "chunk",
            Object::Manifest => "manifest",
        }
    }
}

/// What `put` did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Put {
    /// Written now.
    New,
    /// Already there, with the right size.
    Present,
    /// There with a wrong size, and written again.
    Repaired,
}

/// One record of the index.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Snapshot {
    pub seq: u64,
    /// When the record was written, seconds since 1970.
    pub time: u64,
    /// SHA-256 of the manifest.
    pub id: [u8; 32],
    pub label: String,
    pub files: u64,
    pub dirs: u64,
    pub links: u64,
    pub bytes: u64,
    pub chunks: u64,
    pub new_chunks: u64,
}

/// A cell name is a directory name, so it is kept to a small alphabet.
pub fn cell_name_ok(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= MAX_CELL_NAME
        && name.as_bytes()[0].is_ascii_alphanumeric()
        && name.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_')
}

fn make_dir(path: &Path) -> Result<()> {
    match DirBuilder::new().mode(0o700).create(path) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == io::ErrorKind::AlreadyExists && path.is_dir() => Ok(()),
        Err(e) => Err(Error::io("create the directory", path, e)),
    }
}

/// Makes the name of a new or renamed file durable.
pub fn sync_dir(path: &Path) -> Result<()> {
    File::open(path).and_then(|dir| dir.sync_all()).map_err(|e| Error::io("sync the directory", path, e))
}

pub struct Store {
    cell: String,
    dir: PathBuf,
}

impl Store {
    /// Names the store of `cell` below `root`. Touches nothing on disk.
    pub fn locate(root: &Path, cell: &str) -> Result<Store> {
        if !cell_name_ok(cell) {
            return Err(Error::new(Kind::Usage, format!("cell name not allowed: {cell:?}")));
        }
        Ok(Store { cell: cell.to_string(), dir: root.join(cell) })
    }

    /// Makes the directories of this cell's store, readable by their owner
    /// only. The root must exist already or be creatable in one step.
    pub fn create(&self) -> Result<()> {
        if let Some(root) = self.dir.parent() {
            if !root.as_os_str().is_empty() {
                make_dir(root)?;
            }
        }
        make_dir(&self.dir)?;
        make_dir(&self.dir.join(Object::Chunk.dir()))?;
        make_dir(&self.dir.join(Object::Manifest.dir()))
    }

    pub fn exists(&self) -> bool {
        self.dir.is_dir()
    }

    pub fn cell(&self) -> &str {
        &self.cell
    }

    /// `STORE/CELL`.
    pub fn dir(&self) -> &Path {
        &self.dir
    }

    pub fn index_path(&self) -> PathBuf {
        self.dir.join("index")
    }

    pub fn object_path(&self, object: Object, hash: &[u8; 32]) -> PathBuf {
        let name = hex(hash);
        self.dir.join(object.dir()).join(&name[..2]).join(name)
    }

    /// Stores `data` under `hash`, which the caller computed from it, unless
    /// it is there already. A file of that name is not believed on its name
    /// alone: its size must be right, or it is written again. Directories
    /// that got a new name are added to `touched`, for `sync_dir`.
    pub fn put(&self, object: Object, hash: &[u8; 32], data: &[u8], touched: &mut BTreeSet<PathBuf>) -> Result<Put> {
        static NEXT_TEMP: AtomicU64 = AtomicU64::new(0);
        let path = self.object_path(object, hash);
        let dir = path.parent().expect("an object path has a parent").to_path_buf();
        let outcome = match fs::symlink_metadata(&path) {
            Ok(meta) if meta.is_file() && meta.len() == data.len() as u64 => return Ok(Put::Present),
            Ok(meta) if meta.is_file() => Put::Repaired,
            Ok(_) => {
                return Err(Error::new(Kind::Corrupt, format!("{path:?} in the store is not a regular file")));
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => Put::New,
            Err(e) => return Err(Error::io("look at", &path, e)),
        };
        make_dir(&dir)?;
        // Written under another name in the same directory, synced, then
        // renamed: the final name never holds half a chunk.
        let temp = dir.join(format!(".tmp-{}-{}", std::process::id(), NEXT_TEMP.fetch_add(1, Ordering::SeqCst)));
        let written = (|| {
            let mut file = OpenOptions::new().write(true).create_new(true).mode(0o400).open(&temp)?;
            file.write_all(data)?;
            file.sync_all()?;
            fs::rename(&temp, &path)
        })();
        if let Err(e) = written {
            let _ = fs::remove_file(&temp);
            return Err(Error::io("store", &path, e));
        }
        // The directory holds a new name; so does its parent, if the
        // directory itself is new.
        if let Some(parent) = dir.parent() {
            touched.insert(parent.to_path_buf());
        }
        touched.insert(dir);
        Ok(outcome)
    }

    /// Reads an object and hashes it again. `max_len` bounds the read; a
    /// longer file is refused before it is hashed.
    pub fn read_verified(&self, object: Object, hash: &[u8; 32], max_len: usize) -> Result<Vec<u8>> {
        let path = self.object_path(object, hash);
        let noun = object.noun();
        let corrupt = |why: &str| Error::new(Kind::Corrupt, format!("{noun} {} {why}", hex(hash)));
        match fs::symlink_metadata(&path) {
            Ok(meta) if meta.is_file() => {}
            Ok(_) => return Err(corrupt("is not a regular file")),
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Err(corrupt("is missing from the store")),
            Err(e) => return Err(Error::io("look at", &path, e)),
        }
        let file = File::open(&path).map_err(|e| Error::io("open", &path, e))?;
        let mut data = Vec::new();
        file.take(max_len as u64 + 1).read_to_end(&mut data).map_err(|e| Error::io("read", &path, e))?;
        if data.len() > max_len {
            return Err(corrupt("is longer than it can be"));
        }
        if &sha256::digest(&data) != hash {
            return Err(corrupt("does not match its name: the store is damaged"));
        }
        Ok(data)
    }

    /// Verifies the chain of the index and returns its records.
    pub fn snapshots(&self) -> Result<Vec<Snapshot>> {
        self.index().map(|(snapshots, _)| snapshots)
    }

    /// Verifies the chain of the index and returns its records and its
    /// head: the hash of the last record, or zeros if there is none.
    pub fn index(&self) -> Result<(Vec<Snapshot>, [u8; 32])> {
        let index = self.index_path();
        // `journal::verify` reads a missing file as an empty journal. Here a
        // missing index means there is no such cell.
        if !index.is_file() {
            return Err(Error::new(Kind::NotFound, format!("cell {:?} has no snapshots in this store", self.cell)));
        }
        let records = journal::verify(&index)
            .map_err(|e| Error::new(Kind::Corrupt, format!("index of cell {:?}: {e}", self.cell)))?;
        let head = records.last().map_or([0u8; 32], |record| record.hash);
        let mut snapshots = Vec::with_capacity(records.len());
        for record in records {
            let bad = || {
                let what = format!("index of cell {:?}: record {} is not a snapshot record", self.cell, record.seq);
                Error::new(Kind::Corrupt, what)
            };
            if record.kind != "snapshot" {
                return Err(bad());
            }
            let number = |key: &str| record.get(key).and_then(|v| v.parse::<u64>().ok()).ok_or_else(bad);
            let id = record.get("id").and_then(unhex32).ok_or_else(bad)?;
            if record.get("manifest") != record.get("id") {
                return Err(bad());
            }
            snapshots.push(Snapshot {
                seq: record.seq,
                time: record.time,
                id,
                label: record.get("label").ok_or_else(bad)?.to_string(),
                files: number("files")?,
                dirs: number("dirs")?,
                links: number("links")?,
                bytes: number("bytes")?,
                chunks: number("chunks")?,
                new_chunks: number("new_chunks")?,
            });
        }
        Ok((snapshots, head))
    }
}
