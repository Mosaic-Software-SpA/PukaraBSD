// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Every hard cap of the snapshot store (suggestion S5) and the confinement
//! strings, in one place.

/// Files are cut into pieces of this size. Fixed: a byte inserted at the
/// start of a file changes every chunk after it.
pub const CHUNK_SIZE: usize = 64 * 1024;

/// Most entries (files, directories and symlinks together) in one snapshot.
pub const MAX_ENTRIES: u64 = 1_000_000;
/// Longest path below the workspace, in bytes.
pub const MAX_PATH_LEN: usize = 1024;
/// Deepest nesting of directories.
pub const MAX_DEPTH: usize = 128;
/// Largest single file.
pub const MAX_FILE_SIZE: u64 = 4 * 1024 * 1024 * 1024;
/// Most file bytes in one snapshot.
pub const MAX_TOTAL_BYTES: u64 = 64 * 1024 * 1024 * 1024;
/// Longest target of a symlink, in bytes.
pub const MAX_LINK_TARGET: usize = 1024;
/// Largest manifest. A manifest is held in memory whole.
pub const MAX_MANIFEST_BYTES: usize = 256 * 1024 * 1024;
/// How often a file that changed while it was read is read again.
pub const READ_RETRIES: u32 = 3;
/// Longest label, in bytes.
pub const MAX_LABEL_LEN: usize = 128;
/// Longest cell name.
pub const MAX_CELL_NAME: usize = 32;

/// The caps as values, so that tests can make them small instead of
/// writing gigabytes. `Default` gives the constants above.
#[derive(Debug, Clone)]
pub struct Options {
    pub max_entries: u64,
    pub max_path_len: usize,
    pub max_depth: usize,
    pub max_file_size: u64,
    pub max_total_bytes: u64,
    pub max_link_target: usize,
    pub max_manifest_bytes: usize,
    pub read_retries: u32,
    /// Tests only: called with the path of each file after it was opened and
    /// before it is read, to change the file under the reader.
    #[cfg(test)]
    pub on_open: Option<fn(&std::path::Path)>,
}

impl Default for Options {
    fn default() -> Self {
        Options {
            max_entries: MAX_ENTRIES,
            max_path_len: MAX_PATH_LEN,
            max_depth: MAX_DEPTH,
            max_file_size: MAX_FILE_SIZE,
            max_total_bytes: MAX_TOTAL_BYTES,
            max_link_target: MAX_LINK_TARGET,
            max_manifest_bytes: MAX_MANIFEST_BYTES,
            read_retries: READ_RETRIES,
            #[cfg(test)]
            on_open: None,
        }
    }
}

/// What each command asks of `unveil(2)` and `pledge(2)` once its paths are
/// known. Written from the manual pages; on OpenBSD 8.0 `tests/cli.rs` and
/// `smoke.sh` run every command with them and no violation. "The store" is
/// the directory of the one cell, `STORE/CELL`, not the whole store: no
/// command needs another cell's chunks.
pub struct Confinement {
    /// `take`: the workspace is read; the cell's store is read, written and
    /// created in; the index is locked with flock(2).
    pub take_unveil_workspace: &'static str,
    pub take_unveil_store: &'static str,
    pub take_pledge: &'static str,
    /// `restore`: the cell's store is read; the target (made before the
    /// call, so that its parent need not be opened up) is written and
    /// created in; modes and times are set.
    pub restore_unveil_store: &'static str,
    pub restore_unveil_target: &'static str,
    pub restore_pledge: &'static str,
    /// `list`, `verify`, `check`: the cell's store is read.
    pub read_unveil_store: &'static str,
    pub read_pledge: &'static str,
}

pub const CONFINEMENT: Confinement = Confinement {
    take_unveil_workspace: "r",
    take_unveil_store: "rwc",
    take_pledge: "stdio rpath wpath cpath flock",
    restore_unveil_store: "r",
    restore_unveil_target: "rwc",
    restore_pledge: "stdio rpath wpath cpath fattr",
    read_unveil_store: "r",
    read_pledge: "stdio rpath",
};
