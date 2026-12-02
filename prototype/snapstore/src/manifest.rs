// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The manifest of one snapshot: a deterministic text, one entry per line.
//!
//! ```text
//! pukara-snap-manifest 1
//! d MODE PATH
//! f MODE SIZE MTIME PATH HASH,HASH,...     ("-" in place of the hashes of an empty file)
//! l PATH TARGET
//! ```
//!
//! `MODE` is the permission bits in octal, `SIZE` in bytes, `MTIME` in
//! seconds since 1970; `PATH` is relative to the workspace, with `/` between
//! its parts; each `HASH` is the SHA-256 of one chunk, in order. `PATH` and
//! `TARGET` are escaped as in `pukara_common::journal::escape`. An entry
//! comes after the directory that holds it.
//!
//! The same tree gives the same bytes, so the SHA-256 of the manifest names
//! the snapshot. Nothing about the moment of the snapshot is in it.
//!
//! `parse` trusts nothing. A manifest is read back from a store that a
//! hostile tree was written into, and what it says is about to become paths
//! on disk, so every rule that `restore` relies on is checked here, before
//! the first byte is written.

use crate::limits::{Options, CHUNK_SIZE};
use crate::{Error, Kind, Result};
use pukara_common::{hex, journal, unhex32};
use std::collections::HashSet;

pub const MAGIC: &str = "pukara-snap-manifest 1";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Entry {
    Dir { path: Vec<u8>, mode: u32 },
    File { path: Vec<u8>, mode: u32, size: u64, mtime: i64, chunks: Vec<[u8; 32]> },
    Link { path: Vec<u8>, target: Vec<u8> },
}

impl Entry {
    pub fn path(&self) -> &[u8] {
        match self {
            Entry::Dir { path, .. } | Entry::File { path, .. } | Entry::Link { path, .. } => path,
        }
    }
}

fn byte_is_safe(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b"._:/@+,-".contains(&b)
}

/// `journal::escape` for bytes that need not be UTF-8: a file name on a
/// Unix file system is any bytes without `/` and NUL. For UTF-8 the result
/// is the one of `journal::escape`, which is used whenever it can be.
pub fn escape_bytes(raw: &[u8]) -> String {
    if let Ok(text) = std::str::from_utf8(raw) {
        return journal::escape(text);
    }
    let mut out = String::with_capacity(raw.len());
    for &b in raw {
        if byte_is_safe(b) {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02x}"));
        }
    }
    out
}

/// The inverse of `escape_bytes`. Like `journal::unescape` it accepts only
/// the one spelling that escaping writes.
pub fn unescape_bytes(text: &str) -> Option<Vec<u8>> {
    let raw = text.as_bytes();
    let digit = |c: u8| match c {
        b'0'..=b'9' => Some(c - b'0'),
        b'a'..=b'f' => Some(c - b'a' + 10),
        _ => None,
    };
    let mut out = Vec::with_capacity(raw.len());
    let mut i = 0;
    while i < raw.len() {
        if raw[i] == b'%' {
            let pair = raw.get(i + 1..i + 3)?;
            let value = (digit(pair[0])? << 4) | digit(pair[1])?;
            if byte_is_safe(value) {
                return None;
            }
            out.push(value);
            i += 3;
        } else if byte_is_safe(raw[i]) {
            out.push(raw[i]);
            i += 1;
        } else {
            return None;
        }
    }
    Some(out)
}

/// Number of chunks of a file of `size` bytes.
pub fn chunk_count(size: u64) -> u64 {
    size.div_ceil(CHUNK_SIZE as u64)
}

/// The rules for a path that is about to be joined to a directory: it is
/// relative, and no part of it is empty, `.` or `..`.
pub fn check_path(path: &[u8], options: &Options) -> std::result::Result<(), &'static str> {
    if path.is_empty() {
        return Err("empty path");
    }
    if path.len() > options.max_path_len {
        return Err("path is longer than the cap");
    }
    if path.contains(&0) {
        return Err("NUL in path");
    }
    if path[0] == b'/' {
        return Err("absolute path");
    }
    let mut depth = 0;
    for part in path.split(|&b| b == b'/') {
        if part.is_empty() {
            return Err("empty part in path");
        }
        if part == b"." || part == b".." {
            return Err("'.' or '..' in path");
        }
        depth += 1;
    }
    if depth > options.max_depth + 1 {
        return Err("path is nested deeper than the cap");
    }
    Ok(())
}

pub fn encode(entries: &[Entry]) -> String {
    let mut out = String::new();
    out.push_str(MAGIC);
    out.push('\n');
    for entry in entries {
        match entry {
            Entry::Dir { path, mode } => {
                out.push_str(&format!("d {:o} {}\n", mode, escape_bytes(path)));
            }
            Entry::File { path, mode, size, mtime, chunks } => {
                out.push_str(&format!("f {:o} {} {} {} ", mode, size, mtime, escape_bytes(path)));
                if chunks.is_empty() {
                    out.push('-');
                }
                for (i, chunk) in chunks.iter().enumerate() {
                    if i > 0 {
                        out.push(',');
                    }
                    out.push_str(&hex(chunk));
                }
                out.push('\n');
            }
            Entry::Link { path, target } => {
                out.push_str(&format!("l {} {}\n", escape_bytes(path), escape_bytes(target)));
            }
        }
    }
    out
}

fn parse_mode(text: &str) -> Option<u32> {
    let mode = u32::from_str_radix(text, 8).ok()?;
    // Permission bits only: setuid, setgid and sticky never come back.
    (mode <= 0o777 && format!("{mode:o}") == text).then_some(mode)
}

fn parse_u64(text: &str) -> Option<u64> {
    let n: u64 = text.parse().ok()?;
    (n.to_string() == text).then_some(n)
}

fn parse_i64(text: &str) -> Option<i64> {
    let n: i64 = text.parse().ok()?;
    (n.to_string() == text).then_some(n)
}

/// Parses a manifest and checks every rule: the format, each path, that
/// each entry's parent is a directory declared before it (so nothing can be
/// placed below a symlink or a file), that no path occurs twice, that the
/// chunk list fits the size, and the caps.
pub fn parse(raw: &[u8], options: &Options) -> Result<Vec<Entry>> {
    let bad = |line: usize, why: &str| Error::new(Kind::Manifest, format!("manifest refused at line {line}: {why}"));
    if raw.len() > options.max_manifest_bytes {
        return Err(bad(0, "larger than the cap"));
    }
    let text = std::str::from_utf8(raw).map_err(|_| bad(0, "not UTF-8"))?;
    let Some(body) = text.strip_suffix('\n') else {
        return Err(bad(0, "does not end with a newline"));
    };
    let mut lines = body.split('\n');
    if lines.next() != Some(MAGIC) {
        return Err(bad(1, "first line is not the format name"));
    }

    let mut entries = Vec::new();
    let mut seen: HashSet<Vec<u8>> = HashSet::new();
    let mut dirs: HashSet<Vec<u8>> = HashSet::new();
    let mut total: u64 = 0;
    for (index, line) in lines.enumerate() {
        let number = index + 2;
        let bad = |why: &str| bad(number, why);
        if entries.len() as u64 >= options.max_entries {
            return Err(bad("more entries than the cap"));
        }
        let fields: Vec<&str> = line.split(' ').collect();
        let path_of = |text: &str| -> Result<Vec<u8>> {
            let path = unescape_bytes(text).ok_or_else(|| bad("path is not escaped as it must be"))?;
            check_path(&path, options).map_err(bad)?;
            Ok(path)
        };
        let entry = match fields.as_slice() {
            ["d", mode, path] => {
                let mode = parse_mode(mode).ok_or_else(|| bad("mode is not permission bits in octal"))?;
                Entry::Dir { path: path_of(path)?, mode }
            }
            ["f", mode, size, mtime, path, chunks] => {
                let mode = parse_mode(mode).ok_or_else(|| bad("mode is not permission bits in octal"))?;
                let size = parse_u64(size).ok_or_else(|| bad("bad size"))?;
                let mtime = parse_i64(mtime).ok_or_else(|| bad("bad time"))?;
                let path = path_of(path)?;
                if size > options.max_file_size {
                    return Err(bad("file is larger than the cap"));
                }
                total = total.saturating_add(size);
                if total > options.max_total_bytes {
                    return Err(bad("more bytes than the cap"));
                }
                let chunks: Vec<[u8; 32]> = if *chunks == "-" {
                    Vec::new()
                } else {
                    chunks
                        .split(',')
                        .map(unhex32)
                        .collect::<Option<Vec<_>>>()
                        .ok_or_else(|| bad("chunk name is not 64 hex digits"))?
                };
                if chunks.len() as u64 != chunk_count(size) {
                    return Err(bad("number of chunks does not fit the size"));
                }
                Entry::File { path, mode, size, mtime, chunks }
            }
            ["l", path, target] => {
                let path = path_of(path)?;
                let target = unescape_bytes(target).ok_or_else(|| bad("target is not escaped as it must be"))?;
                if target.is_empty() || target.len() > options.max_link_target || target.contains(&0) {
                    return Err(bad("symlink target is empty, too long or holds a NUL"));
                }
                Entry::Link { path, target }
            }
            _ => return Err(bad("not an entry")),
        };

        let path = entry.path();
        if let Some(slash) = path.iter().rposition(|&b| b == b'/') {
            if !dirs.contains(&path[..slash]) {
                return Err(bad("the parent is not a directory declared before (a symlink, a file, or nothing)"));
            }
        }
        if !seen.insert(path.to_vec()) {
            return Err(bad("path occurs twice"));
        }
        if let Entry::Dir { path, .. } = &entry {
            dirs.insert(path.clone());
        }
        entries.push(entry);
    }
    Ok(entries)
}
