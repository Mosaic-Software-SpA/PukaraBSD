// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The counted authorization broker in its smallest form (plan 26, "Counted
//! authorization for risky work"; decisions BF, BG, BI, BJ).
//!
//! All state is the journal. Every change of state is one journal record,
//! and the tables in memory change only by applying a record that is already
//! on disk: the same `Tables::apply` runs for a record just written and for
//! a record read back at the next start, so what a restart rebuilds is what
//! the broker had.
//!
//! The rules that matter:
//!
//! * a `reserve` record takes one attempt and is on disk before the worker
//!   starts; nothing gives the attempt back, whatever the worker then does,
//!   and a `reserve` with no `result` after it (a crash) stays taken;
//! * every start writes a `boot` record with the next epoch number, and a
//!   request or approval of an earlier epoch is void;
//! * a signature file and an approval text are each accepted once, for good;
//! * a journal that does not verify, or holds a record that does not follow
//!   from the ones before it, stops the broker from starting;
//! * a journal write that fails stops every later change until a restart.

use crate::ops::{self, OpError};
use crate::run::{self, Status};
use crate::text::{self, Request};
use pukara_common::journal::{Journal, JournalError, Record};
use pukara_common::sha256::{self, Sha256};
use pukara_common::hex;
use std::collections::{BTreeMap, BTreeSet};
use std::ffi::OsStr;
use std::fmt;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// The namespace of every approval signature (`ssh-keygen -Y sign -n`). A
/// signature made for any other purpose carries another namespace and does
/// not verify here (second audit, finding 18).
pub const NAMESPACE: &str = "pukara-approval-v1";

/// The identity looked up in the allowed-signers file.
pub const SIGNER_IDENTITY: &str = "approver";

/// The one program that checks signatures, by absolute path.
pub const SSH_KEYGEN: &str = "/usr/bin/ssh-keygen";

/// The whole environment of a worker is `PATH` with this value.
pub const WORKER_PATH: &str = "/usr/bin:/bin";

/// Longest life of a request, in seconds.
pub const MAX_TTL: u64 = 86_400;

/// Most requests of the running epoch that are neither revoked, expired nor
/// used up. One more is refused, so a requester cannot grow the tables
/// without end inside one epoch.
pub const MAX_OPEN_REQUESTS: usize = 256;

/// Bytes kept of each of a worker's two output streams.
pub const OUTPUT_CAP: usize = 64 * 1024;

/// Largest signature file read.
pub const MAX_SIGNATURE_BYTES: u64 = 16 * 1024;

/// Largest signers file and workers table read.
pub const MAX_CONFIG_BYTES: u64 = 256 * 1024;

/// Largest worker file hashed.
pub const MAX_WORKER_BYTES: u64 = 256 * 1024 * 1024;

/// Time limit of a worker unless `serve --timeout` says otherwise.
pub const DEFAULT_WORKER_TIMEOUT: Duration = Duration::from_secs(30);

/// Time limit of one signature check.
const VERIFY_TIMEOUT: Duration = Duration::from_secs(10);

/// Where the broker is told to find its files.
#[derive(Debug, Clone)]
pub struct Config {
    /// Holds `journal`, `requests/` and `broker.sock`. Created with mode
    /// 0700 if missing; refused if group or others can reach into it.
    pub state_dir: PathBuf,
    /// An `ssh-keygen` allowed-signers file.
    pub signers: PathBuf,
    /// The workers table: `OP SHA256HEX /abs/path [/abs/dir]` on each line.
    pub workers: PathBuf,
    pub worker_timeout: Duration,
}

/// Why the broker did not start.
#[derive(Debug)]
pub enum StartError {
    /// A file the broker was pointed at is missing or not acceptable.
    Config(String),
    Io(String),
    /// The journal does not verify, or its records do not follow from one
    /// another. Nothing is dispatched from such a journal.
    Journal(String),
    /// Another broker holds the journal.
    Locked,
}

impl fmt::Display for StartError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            StartError::Config(why) => write!(f, "configuration: {why}"),
            StartError::Io(why) => write!(f, "{why}"),
            StartError::Journal(why) => write!(f, "{why}"),
            StartError::Locked => write!(f, "another broker is using this state directory"),
        }
    }
}

impl std::error::Error for StartError {}

/// The reason of a refusal, in a form a caller can match on.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Code {
    Malformed,
    UnknownOperation,
    BadArgument,
    NotAvailable,
    TooManyOpen,
    UnknownRequest,
    VoidEpoch,
    NotApproved,
    AlreadyApproved,
    OverCount,
    BadSignature,
    Replay,
    Expired,
    Revoked,
    Exhausted,
    WorkerChanged,
    SignersChanged,
    /// The broker could not do its own part (a file, the random source).
    Internal,
    /// A journal write failed earlier; the broker changes nothing until it
    /// is started again.
    BrokerFailed,
}

impl Code {
    pub fn as_str(self) -> &'static str {
        match self {
            Code::Malformed => "malformed",
            Code::UnknownOperation => "unknown-operation",
            Code::BadArgument => "bad-argument",
            Code::NotAvailable => "not-available",
            Code::TooManyOpen => "too-many-open",
            Code::UnknownRequest => "unknown-request",
            Code::VoidEpoch => "void-epoch",
            Code::NotApproved => "not-approved",
            Code::AlreadyApproved => "already-approved",
            Code::OverCount => "over-count",
            Code::BadSignature => "bad-signature",
            Code::Replay => "replay",
            Code::Expired => "expired",
            Code::Revoked => "revoked",
            Code::Exhausted => "exhausted",
            Code::WorkerChanged => "worker-changed",
            Code::SignersChanged => "signers-changed",
            Code::Internal => "internal",
            Code::BrokerFailed => "broker-failed",
        }
    }
}

/// A refused command. Nothing was dispatched.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Refusal {
    pub code: Code,
    pub message: String,
}

impl Refusal {
    pub fn new(code: Code, message: impl Into<String>) -> Refusal {
        Refusal { code, message: message.into() }
    }
}

impl fmt::Display for Refusal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.code.as_str(), self.message)
    }
}

/// One line of the workers table.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Worker {
    /// The SHA-256 the worker file must have.
    pub sha256: String,
    pub path: PathBuf,
    /// Handed to the worker as its first argument, when present.
    pub dir: Option<String>,
}

/// Parses the workers table. Blank lines and lines that start with `#` are
/// skipped; every other line is `OP SHA256HEX /abs/path [/abs/dir]`.
pub fn parse_workers(table: &str) -> Result<BTreeMap<String, Worker>, String> {
    let mut workers = BTreeMap::new();
    for (index, line) in table.lines().enumerate() {
        let line_no = index + 1;
        if line.trim().is_empty() || line.starts_with('#') {
            continue;
        }
        if !line.bytes().all(|b| b == b' ' || b == b'\t' || b.is_ascii_graphic()) {
            return Err(format!("workers table, line {line_no}: character not allowed"));
        }
        let fields: Vec<&str> = line.split_whitespace().collect();
        if fields.len() != 3 && fields.len() != 4 {
            return Err(format!("workers table, line {line_no}: expected OP SHA256 PATH [DIR]"));
        }
        let operation = fields[0];
        if ops::find(operation).is_none() {
            return Err(format!("workers table, line {line_no}: {operation:?} is not an operation"));
        }
        if !ops::ArgKind::Sha256.accepts(fields[1]) {
            return Err(format!("workers table, line {line_no}: the hash is not 64 lower-case hexadecimal digits"));
        }
        // A worker path has the grammar of a worker directory: absolute,
        // plain characters, no "..".
        if !text::worker_dir_ok(fields[2]) {
            return Err(format!("workers table, line {line_no}: the worker path is not a plain absolute path"));
        }
        let dir = match fields.get(3) {
            Some(dir) if text::worker_dir_ok(dir) => Some(dir.to_string()),
            Some(_) => return Err(format!("workers table, line {line_no}: the directory is not a plain absolute path")),
            None => None,
        };
        let worker = Worker { sha256: fields[1].to_string(), path: PathBuf::from(fields[2]), dir };
        if workers.insert(operation.to_string(), worker).is_some() {
            return Err(format!("workers table, line {line_no}: {operation} is listed twice"));
        }
    }
    Ok(workers)
}

/// SHA-256, in hexadecimal, of the regular file at `path`.
pub fn hash_file(path: &Path, limit: u64) -> io::Result<String> {
    let refuse = |why: &str| io::Error::new(io::ErrorKind::InvalidInput, why.to_string());
    if !fs::symlink_metadata(path)?.file_type().is_file() {
        return Err(refuse("not a regular file"));
    }
    let mut file = File::open(path)?;
    let mut hash = Sha256::new();
    let mut buffer = [0u8; 16 * 1024];
    let mut total = 0u64;
    loop {
        let n = match file.read(&mut buffer) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        };
        total += n as u64;
        if total > limit {
            return Err(refuse("file too large"));
        }
        hash.update(&buffer[..n]);
    }
    Ok(hex(&hash.finish()))
}

/// Reads a whole small file, refusing one that is larger than `limit`.
fn read_small(path: &Path, limit: u64) -> io::Result<Vec<u8>> {
    if !fs::metadata(path)?.is_file() {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "not a regular file"));
    }
    let mut bytes = Vec::new();
    File::open(path)?.take(limit + 1).read_to_end(&mut bytes)?;
    if bytes.len() as u64 > limit {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "file too large"));
    }
    Ok(bytes)
}

fn unix_now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Phase {
    Requested,
    Approved,
    Revoked,
}

#[derive(Debug, Clone)]
struct Entry {
    request: Request,
    phase: Phase,
    approved: u32,
    left: u32,
    /// A `reserve` was written and no `result` followed it yet.
    unfinished: bool,
    last_status: Option<String>,
}

/// Everything the journal says, and nothing else.
#[derive(Debug, Default)]
struct Tables {
    instance: String,
    epoch: u64,
    entries: BTreeMap<String, Entry>,
    used_signatures: BTreeSet<String>,
    used_texts: BTreeSet<String>,
}

fn field<'a>(record: &'a Record, key: &str) -> Result<&'a str, String> {
    record.get(key).ok_or_else(|| format!("a {} record has no field {key:?}", record.kind))
}

fn number_field(record: &Record, key: &str) -> Result<u64, String> {
    ops::canonical_number(field(record, key)?).ok_or_else(|| format!("field {key:?} is not a canonical number"))
}

impl Tables {
    /// Applies one record that is on disk. An error means the record does
    /// not follow from the ones before it: the journal was not written by
    /// this program, or by a version of it that this one does not know.
    fn apply(&mut self, record: &Record) -> Result<(), String> {
        if record.kind == "init" {
            if record.seq != 1 {
                return Err("an init record that is not the first record".into());
            }
            let instance = field(record, "instance")?;
            if instance.len() != 32 || !instance.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)) {
                return Err("the instance id is not 32 hexadecimal digits".into());
            }
            self.instance = instance.to_string();
            return Ok(());
        }
        if self.instance.is_empty() {
            return Err("the first record is not an init record".into());
        }
        match record.kind.as_str() {
            "boot" => {
                if number_field(record, "epoch")? != self.epoch + 1 {
                    return Err("a boot record whose epoch is not the previous one plus one".into());
                }
                self.epoch += 1;
            }
            "request" => {
                if self.epoch == 0 {
                    return Err("a request before the first boot record".into());
                }
                let argc = number_field(record, "argc")?;
                let joined = field(record, "args")?;
                let args: Vec<String> =
                    if argc == 0 && joined.is_empty() { Vec::new() } else { joined.split(' ').map(str::to_string).collect() };
                if args.len() as u64 != argc {
                    return Err("a request whose argument count does not match its arguments".into());
                }
                let request = Request {
                    instance: self.instance.clone(),
                    epoch: self.epoch,
                    sequence: record.seq,
                    nonce: field(record, "nonce")?.to_string(),
                    cell: field(record, "cell")?.to_string(),
                    operation: field(record, "op")?.to_string(),
                    args,
                    requested: u32::try_from(number_field(record, "count")?).map_err(|_| "count out of range".to_string())?,
                    expires: number_field(record, "expires")?,
                    worker_sha256: field(record, "worker-sha256")?.to_string(),
                    worker_dir: match field(record, "worker-dir")? {
                        "-" => None,
                        dir => Some(dir.to_string()),
                    },
                };
                request.check()?;
                if number_field(record, "epoch")? != self.epoch {
                    return Err("a request recorded under another epoch than the running one".into());
                }
                let id = request.id();
                if field(record, "id")? != id || field(record, "digest")? != hex(&request.digest()) {
                    return Err("a request whose id or digest does not match its content".into());
                }
                let entry = Entry { request, phase: Phase::Requested, approved: 0, left: 0, unfinished: false, last_status: None };
                if self.entries.insert(id, entry).is_some() {
                    return Err("a request id used twice".into());
                }
            }
            "approve" => {
                let epoch = self.epoch;
                let count = number_field(record, "count")?;
                let signature = field(record, "signature-sha256")?.to_string();
                let text = field(record, "text-sha256")?.to_string();
                if self.used_signatures.contains(&signature) || self.used_texts.contains(&text) {
                    return Err("a signature or an approval text accepted twice".into());
                }
                let entry = self.entries.get_mut(field(record, "id")?).ok_or("an approval of an unknown request")?;
                if entry.phase != Phase::Requested || entry.request.epoch != epoch {
                    return Err("an approval of a request that could not be approved".into());
                }
                if count == 0 || count > u64::from(entry.request.requested) {
                    return Err("an approved count outside 1..=requested".into());
                }
                if text != hex(&sha256::digest(entry.request.approval_text(count as u32).as_bytes())) {
                    return Err("an approval whose text hash does not match the request".into());
                }
                entry.phase = Phase::Approved;
                entry.approved = count as u32;
                entry.left = count as u32;
                self.used_signatures.insert(signature);
                self.used_texts.insert(text);
            }
            "reserve" => {
                let epoch = self.epoch;
                let left = number_field(record, "left")?;
                let entry = self.entries.get_mut(field(record, "id")?).ok_or("a reservation for an unknown request")?;
                if entry.phase != Phase::Approved || entry.request.epoch != epoch || entry.left == 0 {
                    return Err("a reservation that had no attempt to take".into());
                }
                if left != u64::from(entry.left - 1) {
                    return Err("a reservation whose count does not follow".into());
                }
                entry.left -= 1;
                entry.unfinished = true;
            }
            "result" => {
                let status = field(record, "status")?.to_string();
                let entry = self.entries.get_mut(field(record, "id")?).ok_or("a result for an unknown request")?;
                if !entry.unfinished {
                    return Err("a result with no reservation before it".into());
                }
                entry.unfinished = false;
                entry.last_status = Some(status);
            }
            "revoke" => {
                let epoch = self.epoch;
                let entry = self.entries.get_mut(field(record, "id")?).ok_or("a revocation of an unknown request")?;
                if entry.phase == Phase::Revoked || entry.request.epoch != epoch {
                    return Err("a revocation of a request that could not be revoked".into());
                }
                entry.phase = Phase::Revoked;
            }
            // A refusal that was written down. Evidence only.
            "deny" => {}
            other => return Err(format!("a record of unknown kind {other:?}")),
        }
        Ok(())
    }
}

/// What `request` gives back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Requested {
    pub id: String,
    /// The file that holds the canonical request.
    pub file: PathBuf,
    pub request: Request,
}

/// What `approve` gives back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Approved {
    pub id: String,
    pub approved: u32,
    /// The fingerprint `ssh-keygen` printed for the key, or `unknown`.
    pub key: String,
}

/// One attempt, taken and on disk. Whoever holds this runs the worker.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Reservation {
    pub id: String,
    pub worker: Worker,
    /// The worker's arguments: the directory if any, the cell, the rest.
    pub args: Vec<String>,
    /// Attempts left after this one.
    pub left: u32,
}

/// What `dispatch` gives back once the worker is done.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Dispatched {
    pub id: String,
    /// `exit:N`, `signal:N`, `timeout`, `spawn-failed` or `worker-changed`.
    pub status: String,
    pub left: u32,
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
    pub truncated: bool,
    /// False if the `result` record could not be written. The attempt is
    /// spent either way.
    pub result_recorded: bool,
}

/// What `status` gives back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StatusReport {
    pub id: String,
    /// `requested`, `approved`, `exhausted`, `expired`, `revoked` or `void`.
    pub state: &'static str,
    pub request: Request,
    pub approved: u32,
    pub left: u32,
    /// An attempt was taken and no result was recorded for it.
    pub unfinished: bool,
    pub last_status: Option<String>,
}

/// The broker: one per state directory, one thread.
pub struct Broker {
    state_dir: PathBuf,
    signers: PathBuf,
    signers_sha256: String,
    workers_file: PathBuf,
    workers: BTreeMap<String, Worker>,
    worker_timeout: Duration,
    journal: Journal,
    tables: Tables,
    /// Expiry by the monotonic clock, for requests of the running epoch: a
    /// wall clock that is set back does not lengthen an approval.
    deadlines: BTreeMap<String, Instant>,
    /// `/dev/urandom`, opened before the process is confined.
    random: File,
    failed: Option<String>,
}

impl Broker {
    /// Opens the state, replays the journal and starts a new boot epoch.
    /// Moves the whole process to the directory `/`.
    pub fn open(config: Config) -> Result<Broker, StartError> {
        let io_error = |what: &str, path: &Path, e: io::Error| StartError::Io(format!("{what} {}: {e}", path.display()));

        match fs::DirBuilder::new().mode(0o700).create(&config.state_dir) {
            Ok(()) => {}
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {}
            Err(e) => return Err(io_error("cannot create the state directory", &config.state_dir, e)),
        }
        let state_dir = fs::canonicalize(&config.state_dir)
            .map_err(|e| io_error("cannot resolve the state directory", &config.state_dir, e))?;
        let meta = fs::metadata(&state_dir).map_err(|e| io_error("cannot examine", &state_dir, e))?;
        if !meta.is_dir() {
            return Err(StartError::Config(format!("{} is not a directory", state_dir.display())));
        }
        if meta.permissions().mode() & 0o077 != 0 {
            return Err(StartError::Config(format!(
                "{} can be reached by group or others; the state directory must have mode 0700",
                state_dir.display()
            )));
        }
        let requests_dir = state_dir.join("requests");
        match fs::DirBuilder::new().mode(0o700).create(&requests_dir) {
            Ok(()) => {}
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {}
            Err(e) => return Err(io_error("cannot create", &requests_dir, e)),
        }

        let workers_file =
            fs::canonicalize(&config.workers).map_err(|e| io_error("cannot find the workers table", &config.workers, e))?;
        let table = read_small(&workers_file, MAX_CONFIG_BYTES)
            .map_err(|e| io_error("cannot read the workers table", &workers_file, e))?;
        let workers_sha256 = hex(&sha256::digest(&table));
        let table = String::from_utf8(table).map_err(|_| StartError::Config("the workers table is not text".into()))?;
        let workers = parse_workers(&table).map_err(StartError::Config)?;
        for (operation, worker) in &workers {
            // The path in the table is the path that is hashed and run: no
            // symbolic link may stand anywhere in it.
            match fs::canonicalize(&worker.path) {
                Ok(real) if real == worker.path => {}
                Ok(real) => {
                    return Err(StartError::Config(format!(
                        "the worker of {operation}, {}, resolves to {}; give the real path",
                        worker.path.display(),
                        real.display()
                    )))
                }
                Err(e) => return Err(io_error("cannot find the worker", &worker.path, e)),
            }
            if !fs::symlink_metadata(&worker.path).map(|m| m.file_type().is_file()).unwrap_or(false) {
                return Err(StartError::Config(format!("the worker {} is not a regular file", worker.path.display())));
            }
        }

        let signers =
            fs::canonicalize(&config.signers).map_err(|e| io_error("cannot find the signers file", &config.signers, e))?;
        let signers_bytes =
            read_small(&signers, MAX_CONFIG_BYTES).map_err(|e| io_error("cannot read the signers file", &signers, e))?;
        if signers_bytes.is_empty() {
            return Err(StartError::Config("the signers file is empty: nobody could approve".into()));
        }
        let signers_sha256 = hex(&sha256::digest(&signers_bytes));

        // Every path the broker keeps is absolute by now. The process moves
        // to "/" so that workers start there (see run.rs for why the move is
        // here and not in the child).
        run::enter_root().map_err(|e| io_error("cannot change directory to", Path::new("/"), e))?;

        let random = File::open("/dev/urandom").map_err(|e| io_error("cannot open", Path::new("/dev/urandom"), e))?;

        let journal_path = state_dir.join("journal");
        let (journal, records) = match Journal::open(&journal_path) {
            Ok(opened) => opened,
            Err(JournalError::Locked) => return Err(StartError::Locked),
            Err(e @ JournalError::Corrupt { .. }) => {
                return Err(StartError::Journal(format!(
                    "{e}; the broker does not start on a journal that does not verify. Inspect it with: pukara-broker check {}",
                    journal_path.display()
                )))
            }
            Err(e @ JournalError::TornTail { .. }) => {
                // A crash cut the last write short. Nothing was dispatched on
                // that record (the append had not returned), but the bytes
                // could also have been put there by hand, so a person
                // decides: the broker does not repair its own journal.
                return Err(StartError::Journal(format!(
                    "{e}; the broker does not start on a journal that does not verify. Inspect it with: pukara-broker check {0}  \
                     and, if a crash explains it, cut the unfinished record off with: pukara-broker repair {0}",
                    journal_path.display()
                )))
            }
            Err(e) => return Err(StartError::Io(e.to_string())),
        };
        let mut tables = Tables::default();
        for record in &records {
            tables.apply(record).map_err(|why| {
                StartError::Journal(format!(
                    "journal record {} does not follow from the records before it ({why}); the broker does not start. \
                     Inspect it with: pukara-broker check {}",
                    record.seq,
                    journal_path.display()
                ))
            })?;
        }

        let mut broker = Broker {
            state_dir,
            signers,
            signers_sha256,
            workers_file,
            workers,
            worker_timeout: config.worker_timeout,
            journal,
            tables,
            deadlines: BTreeMap::new(),
            random,
            failed: None,
        };
        let started = |r: Refusal| StartError::Io(format!("cannot write the journal: {}", r.message));
        if broker.journal.is_empty() {
            let instance = broker.random_hex().map_err(|e| StartError::Io(format!("cannot read /dev/urandom: {e}")))?;
            broker.record("init", &[("instance", &instance), ("format", "1")]).map_err(started)?;
        }
        let epoch = (broker.tables.epoch + 1).to_string();
        let signers_hash = broker.signers_sha256.clone();
        broker
            .record("boot", &[("epoch", &epoch), ("signers-sha256", &signers_hash), ("workers-sha256", &workers_sha256)])
            .map_err(started)?;
        Ok(broker)
    }

    pub fn state_dir(&self) -> &Path {
        &self.state_dir
    }

    pub fn signers(&self) -> &Path {
        &self.signers
    }

    pub fn workers_file(&self) -> &Path {
        &self.workers_file
    }

    /// The workers table as it was read at the start.
    pub fn workers(&self) -> &BTreeMap<String, Worker> {
        &self.workers
    }

    pub fn instance(&self) -> &str {
        &self.tables.instance
    }

    /// The boot epoch this broker runs in.
    pub fn epoch(&self) -> u64 {
        self.tables.epoch
    }

    pub fn journal_path(&self) -> &Path {
        self.journal.path()
    }

    /// Hash of the last journal record: what an outside anchor would hold.
    pub fn journal_head(&self) -> [u8; 32] {
        self.journal.head()
    }

    fn random_hex(&mut self) -> io::Result<String> {
        let mut bytes = [0u8; 16];
        self.random.read_exact(&mut bytes)?;
        Ok(hex(&bytes))
    }

    fn alive(&self) -> Result<(), Refusal> {
        match &self.failed {
            None => Ok(()),
            Some(why) => Err(Refusal::new(
                Code::BrokerFailed,
                format!("a journal write failed ({why}); nothing changes until the broker is started again"),
            )),
        }
    }

    /// Writes one record and, once it is on disk, applies it.
    fn record(&mut self, kind: &str, fields: &[(&str, &str)]) -> Result<(), Refusal> {
        self.alive()?;
        let applied = match self.journal.append(kind, fields) {
            Ok(record) => self.tables.apply(&record).map_err(|why| format!("wrote a record that does not apply: {why}")),
            Err(e) => Err(e.to_string()),
        };
        if let Err(why) = applied {
            // Whether the record reached the disk is not known. Fail closed.
            self.failed = Some(why);
            return self.alive();
        }
        Ok(())
    }

    /// Writes a refusal down, as evidence, and hands it back. Only refusals
    /// about a known request of the running epoch are written.
    fn denied(&mut self, id: &str, action: &str, code: Code, message: impl Into<String>) -> Refusal {
        let _ = self.record("deny", &[("id", id), ("action", action), ("code", code.as_str())]);
        Refusal::new(code, message)
    }

    fn expired(&self, id: &str, request: &Request) -> bool {
        unix_now() >= request.expires || self.deadlines.get(id).is_some_and(|deadline| Instant::now() >= *deadline)
    }

    fn open_requests(&self) -> usize {
        self.tables
            .entries
            .iter()
            .filter(|(id, entry)| {
                entry.request.epoch == self.tables.epoch
                    && entry.phase != Phase::Revoked
                    && !(entry.phase == Phase::Approved && entry.left == 0)
                    && !self.expired(id, &entry.request)
            })
            .count()
    }

    /// Records a request for `count` attempts of one typed operation on one
    /// cell, good for `ttl` seconds. Nothing is approved by this.
    pub fn request(&mut self, cell: &str, operation: &str, count: u32, ttl: u64, args: &[&str]) -> Result<Requested, Refusal> {
        self.alive()?;
        if !ops::cell_ok(cell) {
            return Err(Refusal::new(Code::BadArgument, "cell name not allowed"));
        }
        if args.len() > ops::MAX_ARGS {
            return Err(Refusal::new(Code::BadArgument, "too many arguments"));
        }
        match ops::validate(operation, args) {
            Ok(_) => {}
            Err(OpError::UnknownOperation) => {
                return Err(Refusal::new(Code::UnknownOperation, "no such operation; the list is closed"))
            }
            Err(OpError::WrongArgumentCount { expected, got }) => {
                return Err(Refusal::new(Code::BadArgument, format!("{operation} takes {expected} arguments, got {got}")))
            }
            Err(OpError::BadArgument { index, label }) => {
                return Err(Refusal::new(Code::BadArgument, format!("argument {} ({label}) not allowed", index + 1)))
            }
        }
        if count == 0 || count > text::MAX_COUNT {
            return Err(Refusal::new(Code::BadArgument, format!("count must be 1..={}", text::MAX_COUNT)));
        }
        if ttl == 0 || ttl > MAX_TTL {
            return Err(Refusal::new(Code::BadArgument, format!("ttl must be 1..={MAX_TTL} seconds")));
        }
        let Some(worker) = self.workers.get(operation).cloned() else {
            return Err(Refusal::new(Code::NotAvailable, format!("{operation} is not available in the alpha: it has no worker")));
        };
        if self.open_requests() >= MAX_OPEN_REQUESTS {
            return Err(Refusal::new(Code::TooManyOpen, "too many open requests; revoke some or wait for them to expire"));
        }

        let nonce = self.random_hex().map_err(|e| Refusal::new(Code::Internal, format!("cannot read /dev/urandom: {e}")))?;
        let request = Request {
            instance: self.tables.instance.clone(),
            epoch: self.tables.epoch,
            sequence: self.journal.len() + 1,
            nonce,
            cell: cell.to_string(),
            operation: operation.to_string(),
            args: args.iter().map(|a| a.to_string()).collect(),
            requested: count,
            expires: unix_now() + ttl,
            worker_sha256: worker.sha256.clone(),
            worker_dir: worker.dir.clone(),
        };
        request.check().map_err(|why| Refusal::new(Code::BadArgument, why))?;
        let id = request.id();
        let file = self.state_dir.join("requests").join(format!("{id}.request"));
        let written = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&file).and_then(|mut f| {
            f.write_all(request.canonical().as_bytes())?;
            f.sync_all()
        });
        if let Err(e) = written {
            let _ = fs::remove_file(&file);
            return Err(Refusal::new(Code::Internal, format!("cannot write the request file: {e}")));
        }
        let recorded = self.record(
            "request",
            &[
                ("id", &id),
                ("epoch", &request.epoch.to_string()),
                ("cell", &request.cell),
                ("op", &request.operation),
                ("argc", &request.args.len().to_string()),
                ("args", &request.args.join(" ")),
                ("count", &request.requested.to_string()),
                ("expires", &request.expires.to_string()),
                ("nonce", &request.nonce),
                ("worker-sha256", &request.worker_sha256),
                ("worker-dir", request.worker_dir.as_deref().unwrap_or("-")),
                ("digest", &hex(&request.digest())),
            ],
        );
        if let Err(refusal) = recorded {
            let _ = fs::remove_file(&file);
            return Err(refusal);
        }
        self.deadlines.insert(id.clone(), Instant::now() + Duration::from_secs(ttl));
        Ok(Requested { id, file, request })
    }

    /// Reads the signature file a caller named. The path must be plain,
    /// absolute and inside the state directory: the broker reads no other
    /// file because a caller asked it to.
    fn read_signature(&self, path: &str) -> Result<Vec<u8>, Refusal> {
        let plain = path.len() <= 1024
            && path.starts_with('/')
            && !path.contains("..")
            && !path.contains("//")
            && path.bytes().all(|b| b.is_ascii_alphanumeric() || b"._/+-".contains(&b));
        if !plain || !Path::new(path).starts_with(&self.state_dir) {
            return Err(Refusal::new(Code::Malformed, "the signature must be a plain absolute path inside the state directory"));
        }
        read_small(Path::new(path), MAX_SIGNATURE_BYTES)
            .map_err(|e| Refusal::new(Code::BadSignature, format!("cannot read the signature file: {e}")))
    }

    /// Checks `signature` over `text` with `ssh-keygen -Y verify`. Gives the
    /// key's fingerprint as `ssh-keygen` printed it, or `unknown`.
    fn verify(&self, text: &str, signature: &[u8]) -> Result<String, String> {
        // ssh-keygen reads the signature from a file. It is given a copy of
        // the bytes that were hashed, so the signature checked is the one
        // recorded, whatever happens to the caller's file meanwhile.
        let copy = self.state_dir.join("verify.sig");
        let _ = fs::remove_file(&copy);
        OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&copy)
            .and_then(|mut f| f.write_all(signature))
            .map_err(|e| format!("cannot write {}: {e}", copy.display()))?;
        let args: [&OsStr; 10] = [
            OsStr::new("-Y"),
            OsStr::new("verify"),
            OsStr::new("-f"),
            self.signers.as_os_str(),
            OsStr::new("-I"),
            OsStr::new(SIGNER_IDENTITY),
            OsStr::new("-n"),
            OsStr::new(NAMESPACE),
            OsStr::new("-s"),
            copy.as_os_str(),
        ];
        let outcome = run::run(Path::new(SSH_KEYGEN), &args, &[], Some(text.as_bytes().to_vec()), VERIFY_TIMEOUT, 4096);
        let _ = fs::remove_file(&copy);
        match outcome.status {
            Status::Exit(0) => {
                let printed = String::from_utf8_lossy(&outcome.stdout);
                let key = printed
                    .split_whitespace()
                    .find(|word| word.starts_with("SHA256:"))
                    .filter(|word| word.len() <= 64 && word.bytes().all(|b| b.is_ascii_alphanumeric() || b":+/=".contains(&b)))
                    .unwrap_or("unknown");
                Ok(key.to_string())
            }
            Status::SpawnFailed => Err(format!("{SSH_KEYGEN} could not be started")),
            other => Err(format!("{SSH_KEYGEN} did not accept the signature ({})", other.describe())),
        }
    }

    /// Accepts a person's signature over the approval text of `(id, count)`.
    /// `count` may be less than what was requested, never more.
    pub fn approve(&mut self, id: &str, count: u32, signature_path: &str) -> Result<Approved, Refusal> {
        self.alive()?;
        if !text::id_ok(id) {
            return Err(Refusal::new(Code::Malformed, "not a request id"));
        }
        if count == 0 {
            return Err(Refusal::new(Code::BadArgument, "the approved count must be at least 1"));
        }
        let signature = self.read_signature(signature_path)?;
        let signature_hash = hex(&sha256::digest(&signature));
        if self.tables.used_signatures.contains(&signature_hash) {
            return Err(Refusal::new(Code::Replay, "this signature was already accepted once"));
        }
        let Some(entry) = self.tables.entries.get(id) else {
            return Err(Refusal::new(Code::UnknownRequest, "no such request"));
        };
        let request = entry.request.clone();
        let phase = entry.phase;
        if request.epoch != self.tables.epoch {
            return Err(Refusal::new(
                Code::VoidEpoch,
                format!(
                    "the request was made in boot epoch {} and the broker is in epoch {}; make a new request",
                    request.epoch, self.tables.epoch
                ),
            ));
        }
        match phase {
            Phase::Requested => {}
            Phase::Approved => return Err(self.denied(id, "approve", Code::AlreadyApproved, "the request is already approved")),
            Phase::Revoked => return Err(self.denied(id, "approve", Code::Revoked, "the request was revoked")),
        }
        if self.expired(id, &request) {
            return Err(self.denied(id, "approve", Code::Expired, "the request has expired"));
        }
        if count > request.requested {
            return Err(self.denied(
                id,
                "approve",
                Code::OverCount,
                format!("{count} is more than the {} that were requested", request.requested),
            ));
        }
        // The signers file may change only across a restart, where the boot
        // record notes its hash.
        match read_small(&self.signers, MAX_CONFIG_BYTES) {
            Ok(bytes) if hex(&sha256::digest(&bytes)) == self.signers_sha256 => {}
            _ => {
                return Err(self.denied(
                    id,
                    "approve",
                    Code::SignersChanged,
                    "the signers file changed since the broker started; start the broker again",
                ))
            }
        }
        let approval_text = request.approval_text(count);
        let text_hash = hex(&sha256::digest(approval_text.as_bytes()));
        if self.tables.used_texts.contains(&text_hash) {
            return Err(self.denied(id, "approve", Code::Replay, "this approval text was already accepted once"));
        }
        let key = match self.verify(&approval_text, &signature) {
            Ok(key) => key,
            Err(why) => return Err(self.denied(id, "approve", Code::BadSignature, why)),
        };
        self.record(
            "approve",
            &[
                ("id", id),
                ("count", &count.to_string()),
                ("signature-sha256", &signature_hash),
                ("text-sha256", &text_hash),
                ("binding", text::BINDING),
                ("namespace", NAMESPACE),
                ("key", &key),
            ],
        )?;
        Ok(Approved { id: id.to_string(), approved: count, key })
    }

    /// The first half of `dispatch`: checks everything, then takes one
    /// attempt and returns only once that is on disk. Public so that a test
    /// can stop here, as a crash would.
    pub fn reserve(&mut self, id: &str) -> Result<Reservation, Refusal> {
        self.alive()?;
        if !text::id_ok(id) {
            return Err(Refusal::new(Code::Malformed, "not a request id"));
        }
        let Some(entry) = self.tables.entries.get(id) else {
            return Err(Refusal::new(Code::UnknownRequest, "no such request"));
        };
        let request = entry.request.clone();
        let (phase, left) = (entry.phase, entry.left);
        if request.epoch != self.tables.epoch {
            return Err(Refusal::new(
                Code::VoidEpoch,
                format!(
                    "the approval belongs to boot epoch {} and the broker is in epoch {}: it is void, make a new request",
                    request.epoch, self.tables.epoch
                ),
            ));
        }
        match phase {
            Phase::Approved => {}
            Phase::Requested => return Err(self.denied(id, "dispatch", Code::NotApproved, "the request is not approved")),
            Phase::Revoked => return Err(self.denied(id, "dispatch", Code::Revoked, "the approval was revoked")),
        }
        if self.expired(id, &request) {
            return Err(self.denied(id, "dispatch", Code::Expired, "the approval has expired"));
        }
        if left == 0 {
            return Err(self.denied(id, "dispatch", Code::Exhausted, "no attempts are left"));
        }
        let Some(worker) = self.workers.get(&request.operation).cloned() else {
            return Err(self.denied(id, "dispatch", Code::NotAvailable, "the operation has no worker"));
        };
        if worker.sha256 != request.worker_sha256 || worker.dir != request.worker_dir {
            return Err(self.denied(id, "dispatch", Code::WorkerChanged, "the workers table does not match the approval"));
        }
        match hash_file(&worker.path, MAX_WORKER_BYTES) {
            Ok(found) if found == request.worker_sha256 => {}
            Ok(_) => {
                return Err(self.denied(id, "dispatch", Code::WorkerChanged, "the worker file is not the one that was approved"))
            }
            Err(e) => return Err(self.denied(id, "dispatch", Code::WorkerChanged, format!("cannot hash the worker: {e}"))),
        }

        // The attempt is taken here, and the worker starts only after this
        // returns: Journal::append returns once the record is synced.
        self.record("reserve", &[("id", id), ("left", &(left - 1).to_string())])?;

        let mut args = Vec::new();
        if let Some(dir) = &worker.dir {
            args.push(dir.clone());
        }
        args.push(request.cell.clone());
        args.extend(request.args.iter().cloned());
        Ok(Reservation { id: id.to_string(), worker, args, left: left - 1 })
    }

    /// Takes one attempt, runs the worker, records how it ended. The attempt
    /// is spent as soon as it is taken, whatever the worker does.
    pub fn dispatch(&mut self, id: &str) -> Result<Dispatched, Refusal> {
        let reservation = self.reserve(id)?;
        // Hashed once more, as late as this program can: what remains is the
        // window between this and the exec by path.
        let unchanged = hash_file(&reservation.worker.path, MAX_WORKER_BYTES).is_ok_and(|h| h == reservation.worker.sha256);
        let (status, stdout, stderr, truncated) = if unchanged {
            let args: Vec<&OsStr> = reservation.args.iter().map(OsStr::new).collect();
            let outcome =
                run::run(&reservation.worker.path, &args, &[("PATH", WORKER_PATH)], None, self.worker_timeout, OUTPUT_CAP);
            (outcome.status.describe(), outcome.stdout, outcome.stderr, outcome.truncated)
        } else {
            ("worker-changed".to_string(), Vec::new(), Vec::new(), false)
        };
        let result_recorded = self.record("result", &[("id", id), ("status", &status)]).is_ok();
        Ok(Dispatched { id: id.to_string(), status, left: reservation.left, stdout, stderr, truncated, result_recorded })
    }

    /// Stops every later attempt of a request. A worker that is running is
    /// not interrupted (the broker has one thread; decision BJ's commit
    /// point is the worker's business).
    pub fn revoke(&mut self, id: &str) -> Result<(), Refusal> {
        self.alive()?;
        if !text::id_ok(id) {
            return Err(Refusal::new(Code::Malformed, "not a request id"));
        }
        let Some(entry) = self.tables.entries.get(id) else {
            return Err(Refusal::new(Code::UnknownRequest, "no such request"));
        };
        if entry.request.epoch != self.tables.epoch {
            return Err(Refusal::new(Code::VoidEpoch, "the request belongs to an earlier boot epoch and is void already"));
        }
        if entry.phase == Phase::Revoked {
            return Err(Refusal::new(Code::Revoked, "the request is already revoked"));
        }
        self.record("revoke", &[("id", id)])
    }

    /// What the journal says about a request. Changes nothing.
    pub fn status(&self, id: &str) -> Result<StatusReport, Refusal> {
        if !text::id_ok(id) {
            return Err(Refusal::new(Code::Malformed, "not a request id"));
        }
        let Some(entry) = self.tables.entries.get(id) else {
            return Err(Refusal::new(Code::UnknownRequest, "no such request"));
        };
        let state = if entry.request.epoch != self.tables.epoch {
            "void"
        } else if entry.phase == Phase::Revoked {
            "revoked"
        } else if self.expired(id, &entry.request) {
            "expired"
        } else if entry.phase == Phase::Requested {
            "requested"
        } else if entry.left == 0 {
            "exhausted"
        } else {
            "approved"
        };
        Ok(StatusReport {
            id: id.to_string(),
            state,
            request: entry.request.clone(),
            approved: entry.approved,
            left: entry.left,
            unfinished: entry.unfinished,
            last_status: entry.last_status.clone(),
        })
    }
}

/// The approval text of `(id, approved)`, computed from the request file in
/// the state directory. This is what a person is shown and signs; `approve`
/// computes the same bytes from the journal. If the file was altered, the
/// two differ and the signature does not verify.
pub fn approval_text_from_state(state_dir: &Path, id: &str, approved: u32) -> Result<String, String> {
    if !text::id_ok(id) {
        return Err("not a request id".into());
    }
    let file = state_dir.join("requests").join(format!("{id}.request"));
    let bytes = read_small(&file, 64 * 1024).map_err(|e| format!("cannot read {}: {e}", file.display()))?;
    let canonical = String::from_utf8(bytes).map_err(|_| format!("{} is not text", file.display()))?;
    let request = Request::parse(&canonical).map_err(|why| format!("{}: {why}", file.display()))?;
    if request.id() != id {
        return Err(format!("{} does not hold request {id}", file.display()));
    }
    if approved == 0 || approved > request.requested {
        return Err(format!("the approved count must be 1..={}", request.requested));
    }
    Ok(request.approval_text(approved))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn workers_table_grammar() {
        let hash = "ab".repeat(32);
        let table = format!(
            "# comment\n\negress-allow {hash} /usr/libexec/pukara/egress-allow\negress-deny\t{hash}\t/w/deny /var/pukara/egress\n"
        );
        let workers = parse_workers(&table).unwrap();
        assert_eq!(workers.len(), 2);
        assert_eq!(workers["egress-allow"].dir, None);
        assert_eq!(workers["egress-deny"].dir.as_deref(), Some("/var/pukara/egress"));
        assert_eq!(workers["egress-deny"].path, PathBuf::from("/w/deny"));
        let bad = [
            format!("run {hash} /bin/sh\n"),
            format!("egress-allow {hash}\n"),
            format!("egress-allow {hash} relative/path\n"),
            format!("egress-allow {hash} /a/../b\n"),
            format!("egress-allow {hash} /a /b /c\n"),
            format!("egress-allow {hash} /a b\n"),
            format!("egress-allow {} /a\n", "AB".repeat(32)),
            format!("egress-allow {} /a\n", "ab".repeat(31)),
            format!("egress-allow {hash} /a\negress-allow {hash} /b\n"),
            format!("egress-allow {hash} /a$(id)\n"),
            format!("egress-allow {hash} /a /d;x\n"),
            format!("egress-allow {hash} /\u{e9}\n"),
        ];
        for table in bad {
            assert!(parse_workers(&table).is_err(), "accepted: {table:?}");
        }
    }

    #[test]
    fn codes_are_distinct_single_words() {
        let all = [
            Code::Malformed,
            Code::UnknownOperation,
            Code::BadArgument,
            Code::NotAvailable,
            Code::TooManyOpen,
            Code::UnknownRequest,
            Code::VoidEpoch,
            Code::NotApproved,
            Code::AlreadyApproved,
            Code::OverCount,
            Code::BadSignature,
            Code::Replay,
            Code::Expired,
            Code::Revoked,
            Code::Exhausted,
            Code::WorkerChanged,
            Code::SignersChanged,
            Code::Internal,
            Code::BrokerFailed,
        ];
        let words: BTreeSet<&str> = all.iter().map(|c| c.as_str()).collect();
        assert_eq!(words.len(), all.len());
        assert!(words.iter().all(|w| w.bytes().all(|b| b.is_ascii_lowercase() || b == b'-')));
    }
}
