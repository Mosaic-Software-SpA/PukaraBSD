// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! An append-only, hash-chained journal (decision BG; the audit log of plan
//! 21 has the same shape).
//!
//! One record is one line of text:
//!
//! ```text
//! SEQ <TAB> UNIX-TIME <TAB> KIND <TAB> key=value;key=value <TAB> HASH
//! ```
//!
//! `HASH` is the SHA-256, in hexadecimal, of the previous record's hash, a
//! newline, and everything on this line before the last tab. The first record
//! chains to 64 zeros. Sequence numbers start at 1 and rise by one.
//!
//! What this does and does not give. A changed, removed or reordered record
//! breaks the chain from that point on, and `open` then refuses the journal.
//! Cutting records off the end, or replacing the whole file with an older
//! copy, is NOT detected by the chain alone: the head has to be anchored
//! somewhere the writer of the disk cannot reach (a TPM counter, decision BG;
//! second audit, finding 14). `Journal::head` exists so that a caller can do
//! that. The alpha has no such anchor.

use crate::sha256::Sha256;
use crate::{hex, unhex32};
use std::fmt;
use std::fs::{File, OpenOptions};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

/// Longest record line accepted, in bytes. A hard cap (suggestion S5).
pub const MAX_LINE: usize = 64 * 1024;

const GENESIS: [u8; 32] = [0; 32];

/// One parsed record.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Record {
    pub seq: u64,
    pub time: u64,
    pub kind: String,
    pub fields: Vec<(String, String)>,
    pub hash: [u8; 32],
}

impl Record {
    /// The value of the first field named `key`.
    pub fn get(&self, key: &str) -> Option<&str> {
        self.fields.iter().find(|(k, _)| k == key).map(|(_, v)| v.as_str())
    }
}

#[derive(Debug)]
pub enum JournalError {
    Io(io::Error),
    /// The journal does not verify; the number is the line, from 1.
    Corrupt { line: u64, reason: String },
    /// Everything verifies up to a last line that has no newline: a write
    /// that a crash cut short. `bytes` is the length of that fragment. The
    /// record was never acknowledged to its writer (`append` returns only
    /// after a sync), so nothing was done on its strength, and
    /// `remove_torn_tail` may cut it off. It is reported and not repaired
    /// silently, because the same bytes can be made by hand.
    TornTail { line: u64, bytes: u64 },
    /// Another process holds the journal.
    Locked,
    /// A kind or key that the format cannot carry.
    BadName(String),
}

impl fmt::Display for JournalError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            JournalError::Io(e) => write!(f, "journal: {e}"),
            JournalError::Corrupt { line, reason } => {
                write!(f, "journal does not verify at line {line}: {reason}")
            }
            JournalError::TornTail { line, bytes } => write!(
                f,
                "journal ends in an unfinished record at line {line} ({bytes} bytes): \
                 a write was cut short; the records before it verify"
            ),
            JournalError::Locked => write!(f, "journal is in use by another process"),
            JournalError::BadName(n) => write!(f, "journal: name not allowed: {n:?}"),
        }
    }
}

impl std::error::Error for JournalError {}

impl From<io::Error> for JournalError {
    fn from(e: io::Error) -> Self {
        JournalError::Io(e)
    }
}

fn name_ok(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 64
        && name.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_')
}

/// Percent-encodes every byte outside a small safe set, so that a value can
/// never contain a tab, a newline, `;` or `=`.
pub fn escape(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for &b in value.as_bytes() {
        let safe = b.is_ascii_alphanumeric() || b"._:/@+,-".contains(&b);
        if safe {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02x}"));
        }
    }
    out
}

/// The inverse of `escape`. Rejects anything `escape` would not have written.
pub fn unescape(text: &str) -> Option<String> {
    let raw = text.as_bytes();
    let mut out = Vec::with_capacity(raw.len());
    let mut i = 0;
    while i < raw.len() {
        let b = raw[i];
        if b == b'%' {
            let pair = raw.get(i + 1..i + 3)?;
            let digit = |c: u8| match c {
                b'0'..=b'9' => Some(c - b'0'),
                b'a'..=b'f' => Some(c - b'a' + 10),
                _ => None,
            };
            let value = (digit(pair[0])? << 4) | digit(pair[1])?;
            let safe = value.is_ascii_alphanumeric() || b"._:/@+,-".contains(&value);
            if safe {
                return None; // not canonical: this byte is written bare
            }
            out.push(value);
            i += 3;
        } else if b.is_ascii_alphanumeric() || b"._:/@+,-".contains(&b) {
            out.push(b);
            i += 1;
        } else {
            return None;
        }
    }
    String::from_utf8(out).ok()
}

fn chain(previous: &[u8; 32], body: &str) -> [u8; 32] {
    let mut hash = Sha256::new();
    hash.update(hex(previous).as_bytes());
    hash.update(b"\n");
    hash.update(body.as_bytes());
    hash.finish()
}

fn corrupt(line: u64, reason: &str) -> JournalError {
    JournalError::Corrupt { line, reason: reason.to_string() }
}

fn parse_line(line_no: u64, line: &str, previous: &[u8; 32], expect_seq: u64) -> Result<Record, JournalError> {
    let (body, hash_text) = line.rsplit_once('\t').ok_or_else(|| corrupt(line_no, "no hash"))?;
    let hash = unhex32(hash_text).ok_or_else(|| corrupt(line_no, "hash is not 64 hex digits"))?;
    if chain(previous, body) != hash {
        return Err(corrupt(line_no, "hash does not match the chain"));
    }
    let parts: Vec<&str> = body.split('\t').collect();
    if parts.len() != 4 {
        return Err(corrupt(line_no, "wrong number of columns"));
    }
    let canonical_number = |text: &str| -> Option<u64> {
        let n: u64 = text.parse().ok()?;
        (n.to_string() == text).then_some(n)
    };
    let seq = canonical_number(parts[0]).ok_or_else(|| corrupt(line_no, "bad sequence number"))?;
    if seq != expect_seq {
        return Err(corrupt(line_no, "sequence number out of order"));
    }
    let time = canonical_number(parts[1]).ok_or_else(|| corrupt(line_no, "bad time"))?;
    if !name_ok(parts[2]) {
        return Err(corrupt(line_no, "bad kind"));
    }
    let mut fields = Vec::new();
    if !parts[3].is_empty() {
        for pair in parts[3].split(';') {
            let (k, v) = pair.split_once('=').ok_or_else(|| corrupt(line_no, "field without '='"))?;
            if !name_ok(k) {
                return Err(corrupt(line_no, "bad field name"));
            }
            let v = unescape(v).ok_or_else(|| corrupt(line_no, "bad field value"))?;
            fields.push((k.to_string(), v));
        }
    }
    Ok(Record { seq, time, kind: parts[2].to_string(), fields, hash })
}

fn read_all(path: &Path) -> Result<Vec<Record>, JournalError> {
    let file = match File::open(path) {
        Ok(f) => f,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
        Err(e) => return Err(e.into()),
    };
    let mut reader = BufReader::new(file);
    let mut records = Vec::new();
    let mut previous = GENESIS;
    let mut line_no = 0u64;
    loop {
        let mut raw = Vec::new();
        let n = reader.by_ref().take(MAX_LINE as u64 + 1).read_until(b'\n', &mut raw)?;
        if n == 0 {
            break;
        }
        line_no += 1;
        if raw.last() != Some(&b'\n') {
            if raw.len() > MAX_LINE {
                return Err(corrupt(line_no, "line longer than the cap"));
            }
            // No newline and nothing after it: the last write was cut short.
            // Every record before it has already verified.
            return Err(JournalError::TornTail { line: line_no, bytes: raw.len() as u64 });
        }
        raw.pop();
        let line = String::from_utf8(raw).map_err(|_| corrupt(line_no, "not UTF-8"))?;
        let record = parse_line(line_no, &line, &previous, line_no)?;
        previous = record.hash;
        records.push(record);
    }
    Ok(records)
}

/// Checks the whole chain of the journal at `path` and returns its records.
/// A missing file is an empty journal. It takes no lock: run against a
/// journal that is being written, it can see half a record and report
/// `TornTail` although nothing is wrong.
pub fn verify(path: &Path) -> Result<Vec<Record>, JournalError> {
    read_all(path)
}

/// Cuts an unfinished last record off the journal at `path` and returns how
/// many bytes went. Does nothing, and returns 0, if the journal verifies as
/// it is; fails if it is corrupt in any other way. Takes the writer's lock,
/// so it cannot run under a live writer.
pub fn remove_torn_tail(path: &Path) -> Result<u64, JournalError> {
    let file = OpenOptions::new().read(true).write(true).open(path)?;
    lock_exclusive(&file)?;
    match read_all(path) {
        Ok(_) => Ok(0),
        Err(JournalError::TornTail { bytes, .. }) => {
            let length = file.metadata()?.len();
            file.set_len(length - bytes)?;
            file.sync_all()?;
            read_all(path)?;
            Ok(bytes)
        }
        Err(other) => Err(other),
    }
}

/// An open journal that this process alone may append to.
pub struct Journal {
    file: File,
    path: PathBuf,
    head: [u8; 32],
    next_seq: u64,
}

impl Journal {
    /// Opens the journal, creating it if it is missing, verifies every record
    /// and takes an exclusive lock. Returns the records already in it.
    pub fn open(path: &Path) -> Result<(Journal, Vec<Record>), JournalError> {
        // Owner only: the journal names cells, operations and destinations.
        let file = {
            use std::os::unix::fs::OpenOptionsExt;
            OpenOptions::new().append(true).create(true).mode(0o600).open(path)?
        };
        lock_exclusive(&file)?;
        // Verify only after the lock is held, so no other writer can add a
        // record between the check and the first append.
        let records = read_all(path)?;
        let head = records.last().map_or(GENESIS, |r| r.hash);
        let next_seq = records.len() as u64 + 1;
        // A new file's name must be on disk before its first record counts.
        if let Some(parent) = path.parent() {
            let parent = if parent.as_os_str().is_empty() { Path::new(".") } else { parent };
            File::open(parent)?.sync_all()?;
        }
        Ok((Journal { file, path: path.to_path_buf(), head, next_seq }, records))
    }

    /// Appends one record and returns only once it is on disk. A caller that
    /// is about to act on the record acts after this returns, never before.
    pub fn append(&mut self, kind: &str, fields: &[(&str, &str)]) -> Result<Record, JournalError> {
        if !name_ok(kind) {
            return Err(JournalError::BadName(kind.to_string()));
        }
        let mut joined = String::new();
        for (i, (k, v)) in fields.iter().enumerate() {
            if !name_ok(k) {
                return Err(JournalError::BadName(k.to_string()));
            }
            if i > 0 {
                joined.push(';');
            }
            joined.push_str(k);
            joined.push('=');
            joined.push_str(&escape(v));
        }
        let time = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs());
        let body = format!("{}\t{}\t{}\t{}", self.next_seq, time, kind, joined);
        let hash = chain(&self.head, &body);
        let line = format!("{}\t{}\n", body, hex(&hash));
        if line.len() > MAX_LINE {
            return Err(JournalError::Io(io::Error::new(io::ErrorKind::InvalidInput, "record too long")));
        }
        self.file.write_all(line.as_bytes())?;
        self.file.sync_all()?;
        let record = Record {
            seq: self.next_seq,
            time,
            kind: kind.to_string(),
            fields: fields.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect(),
            hash,
        };
        self.head = hash;
        self.next_seq += 1;
        Ok(record)
    }

    /// Hash of the last record: what an outside anchor would store.
    pub fn head(&self) -> [u8; 32] {
        self.head
    }

    /// Number of records in the journal.
    pub fn len(&self) -> u64 {
        self.next_seq - 1
    }

    pub fn is_empty(&self) -> bool {
        self.next_seq == 1
    }

    pub fn path(&self) -> &Path {
        &self.path
    }
}

fn lock_exclusive(file: &File) -> Result<(), JournalError> {
    use std::os::fd::AsRawFd;
    use std::os::raw::c_int;
    extern "C" {
        fn flock(fd: c_int, operation: c_int) -> c_int;
    }
    // LOCK_EX | LOCK_NB: the same values on OpenBSD and Linux.
    const LOCK_EX_NB: c_int = 2 | 4;
    // SAFETY: flock(2) takes a descriptor and a flag word and touches no
    // memory; the descriptor is open for as long as `file` is borrowed.
    let rc = unsafe { flock(file.as_raw_fd(), LOCK_EX_NB) };
    if rc == 0 {
        return Ok(());
    }
    let error = io::Error::last_os_error();
    if error.kind() == io::ErrorKind::WouldBlock {
        Err(JournalError::Locked)
    } else {
        Err(JournalError::Io(error))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn scratch(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("pukara-journal-{}-{}", name, std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir.join("journal")
    }

    #[test]
    fn append_and_reopen() {
        let path = scratch("reopen");
        let (mut journal, old) = Journal::open(&path).unwrap();
        assert!(old.is_empty());
        journal.append("boot", &[]).unwrap();
        journal.append("reserve", &[("id", "a1"), ("note", "tab\there; a=b\nline")]).unwrap();
        let head = journal.head();
        drop(journal);
        let (journal, old) = Journal::open(&path).unwrap();
        assert_eq!(old.len(), 2);
        assert_eq!(old[1].get("note"), Some("tab\there; a=b\nline"));
        assert_eq!(journal.head(), head);
        assert_eq!(journal.len(), 2);
    }

    #[test]
    fn second_writer_is_refused() {
        let path = scratch("lock");
        let (_first, _) = Journal::open(&path).unwrap();
        assert!(matches!(Journal::open(&path), Err(JournalError::Locked)));
    }

    #[test]
    fn every_single_byte_change_is_detected() {
        let path = scratch("tamper");
        let (mut journal, _) = Journal::open(&path).unwrap();
        journal.append("boot", &[]).unwrap();
        journal.append("reserve", &[("id", "a1"), ("left", "2")]).unwrap();
        journal.append("reserve", &[("id", "a1"), ("left", "1")]).unwrap();
        drop(journal);
        let good = fs::read(&path).unwrap();
        assert_eq!(verify(&path).unwrap().len(), 3);
        for i in 0..good.len() {
            let mut bad = good.clone();
            bad[i] ^= 1;
            fs::write(&path, &bad).unwrap();
            assert!(verify(&path).is_err(), "a change at byte {i} went unnoticed");
        }
    }

    #[test]
    fn removed_or_swapped_records_are_detected() {
        let path = scratch("reorder");
        let (mut journal, _) = Journal::open(&path).unwrap();
        for i in 0..4 {
            journal.append("n", &[("i", &i.to_string())]).unwrap();
        }
        drop(journal);
        let text = fs::read_to_string(&path).unwrap();
        let lines: Vec<&str> = text.lines().collect();
        let without_second = [lines[0], lines[2], lines[3]].join("\n") + "\n";
        fs::write(&path, without_second).unwrap();
        assert!(verify(&path).is_err());
        let swapped = [lines[0], lines[2], lines[1], lines[3]].join("\n") + "\n";
        fs::write(&path, swapped).unwrap();
        assert!(verify(&path).is_err());
        let no_final_newline = text.trim_end().to_string();
        fs::write(&path, no_final_newline).unwrap();
        assert!(matches!(verify(&path), Err(JournalError::TornTail { line: 4, .. })));
    }

    // Stated limit, kept as a test so that nobody claims otherwise: cutting
    // whole records off the end still verifies. Only an outside anchor of the
    // head can catch it.
    #[test]
    fn truncation_at_a_record_boundary_is_not_detected() {
        let path = scratch("truncate");
        let (mut journal, _) = Journal::open(&path).unwrap();
        journal.append("a", &[]).unwrap();
        let head_after_one = journal.head();
        journal.append("b", &[]).unwrap();
        let head_after_two = journal.head();
        drop(journal);
        let text = fs::read_to_string(&path).unwrap();
        let first_line_end = text.find('\n').unwrap() + 1;
        fs::write(&path, &text[..first_line_end]).unwrap();
        let (journal, records) = Journal::open(&path).unwrap();
        assert_eq!(records.len(), 1);
        assert_eq!(journal.head(), head_after_one);
        assert_ne!(journal.head(), head_after_two);
    }

    #[test]
    fn a_torn_tail_is_reported_and_can_be_cut_off() {
        let path = scratch("torn");
        let (mut journal, _) = Journal::open(&path).unwrap();
        journal.append("a", &[]).unwrap();
        journal.append("b", &[]).unwrap();
        let head = journal.head();
        drop(journal);
        let whole = fs::read(&path).unwrap();
        // A third record whose write stopped half way.
        let mut torn = whole.clone();
        torn.extend_from_slice(b"3\t1796169600\tc\t");
        fs::write(&path, &torn).unwrap();
        assert!(matches!(Journal::open(&path), Err(JournalError::TornTail { line: 3, bytes: 15 })));
        assert_eq!(remove_torn_tail(&path).unwrap(), 15);
        assert_eq!(fs::read(&path).unwrap(), whole);
        assert_eq!(remove_torn_tail(&path).unwrap(), 0);
        let (journal, records) = Journal::open(&path).unwrap();
        assert_eq!(records.len(), 2);
        assert_eq!(journal.head(), head);
        // A change inside a finished record is not a torn tail and is not cut.
        let mut bad = whole.clone();
        bad[5] ^= 1;
        fs::write(&path, &bad).unwrap();
        drop(journal);
        assert!(matches!(remove_torn_tail(&path), Err(JournalError::Corrupt { .. })));
        assert_eq!(fs::read(&path).unwrap(), bad);
    }

    #[test]
    fn the_journal_is_readable_by_its_owner_only() {
        use std::os::unix::fs::PermissionsExt;
        let path = scratch("mode");
        let (_journal, _) = Journal::open(&path).unwrap();
        assert_eq!(fs::metadata(&path).unwrap().permissions().mode() & 0o777, 0o600);
    }

    #[test]
    fn names_and_values() {
        let path = scratch("names");
        let (mut journal, _) = Journal::open(&path).unwrap();
        assert!(matches!(journal.append("Bad Kind", &[]), Err(JournalError::BadName(_))));
        assert!(matches!(journal.append("k", &[("a=b", "x")]), Err(JournalError::BadName(_))));
        assert_eq!(unescape(&escape("π;=\t%")).as_deref(), Some("π;=\t%"));
        assert_eq!(unescape("%41"), None); // 'A' must be written bare
        assert_eq!(unescape("%zz"), None);
        assert_eq!(unescape("a b"), None);
    }
}
