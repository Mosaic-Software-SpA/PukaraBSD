// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! `pukara-snap`: a content-addressed chunk store for workspace snapshots
//! (plan 07, decision P; second audit, finding 27). See `README.md` for the
//! formats and for what this prototype does not do.

pub mod cli;
pub mod limits;
pub mod manifest;
pub mod restore;
pub mod store;
pub mod take;

#[cfg(test)]
mod tests;

use std::fmt;
use std::io;
use std::path::Path;

/// What went wrong, in classes that a caller (and a test) can tell apart.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    /// An argument that cannot be right: a cell name, a label, an id.
    Usage,
    /// The system refused an operation.
    Io,
    /// A hard cap was reached.
    Cap,
    /// A file that is neither a regular file, a directory nor a symlink.
    Special,
    /// The workspace changed while it was being read.
    Changed,
    /// The store does not hold what its names say.
    Corrupt,
    /// A manifest that breaks the format or its rules.
    Manifest,
    /// A rule of this program said no.
    Refused,
    /// No such cell or snapshot.
    NotFound,
}

#[derive(Debug)]
pub struct Error {
    pub kind: Kind,
    pub message: String,
}

impl Error {
    pub fn new(kind: Kind, message: impl Into<String>) -> Error {
        Error { kind, message: message.into() }
    }

    /// An error of the system, with what was being done and to which path.
    /// The path is printed with its odd bytes escaped.
    pub fn io(doing: &str, path: &Path, error: io::Error) -> Error {
        Error::new(Kind::Io, format!("cannot {doing} {path:?}: {error}"))
    }
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for Error {}

pub type Result<T> = std::result::Result<T, Error>;
