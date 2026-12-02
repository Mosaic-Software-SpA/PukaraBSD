// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The proxy of one cell: accept, decide, log, relay.
//!
//! The order for one connection is fixed:
//!
//! 1. read the request head (capped, timed);
//! 2. parse it: only `CONNECT host:port`;
//! 3. read the allow-list afresh and look the destination up, exactly;
//! 4. resolve the name here (a cell has no DNS, decision O);
//! 5. drop every address that is internal (`addr::classify`);
//! 6. connect to one of the addresses that were checked, never to the name;
//! 7. write the `allow` record and wait until it is on disk;
//! 8. answer 200 and relay bytes until both sides are done or nothing moves.
//!
//! A refusal at any step is logged before it is answered. If the log cannot
//! be written, nothing is allowed any more.

use crate::addr::{classify, AddrClass};
use crate::allow::{self, cell_name_ok, Host};
use crate::limits::{
    Limits, CONFINEMENT, DRAIN_BYTES, DRAIN_TIMEOUT, MAX_CONNECTIONS_CEILING, MAX_HEAD_BYTES, MAX_RESOLVED_ADDRS,
    REFUSE_QUEUE, RELAY_BUFFER, REPLY_TIMEOUT,
};
use crate::request::{parse_request, read_head, HeadError, RequestError};
use pukara_common::journal::Journal;
use pukara_common::sandbox::{self, Confined};
use std::io::{self, Read, Write};
use std::net::{Shutdown, SocketAddr, TcpListener, TcpStream, ToSocketAddrs};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicU8, AtomicUsize, Ordering};
use std::sync::mpsc::{sync_channel, Receiver};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

/// Turns a name and a port into addresses. The proxy calls it once for each
/// request and connects only to what it returned.
pub type Resolver = Arc<dyn Fn(&str, u16) -> io::Result<Vec<SocketAddr>> + Send + Sync>;

/// The resolver of the system, through `ToSocketAddrs`. Its answers are
/// trusted and it has no timeout of its own that this code controls.
pub fn system_resolver() -> Resolver {
    Arc::new(|name: &str, port: u16| (name, port).to_socket_addrs().map(|found| found.collect()))
}

pub struct Config {
    pub cell: String,
    pub allow_dir: PathBuf,
    pub log: PathBuf,
    /// FOR TESTS ONLY: do not refuse internal addresses.
    pub allow_internal: bool,
    pub limits: Limits,
    pub resolver: Resolver,
}

pub const ALLOW_INTERNAL_WARNING: &str = "WARNING: --allow-internal is on. Loopback, private and link-local \
     addresses are NOT refused. This switch exists for tests only; a proxy run this way protects nothing on \
     this host or its network.";

struct Log {
    journal: Journal,
    /// Set by the first failed append. The journal may then end in half a
    /// record, so nothing more is written, and nothing more is allowed.
    broken: bool,
}

struct Shared {
    cell: String,
    allow_dir: PathBuf,
    allow_internal: bool,
    limits: Limits,
    resolver: Resolver,
    log: Mutex<Log>,
    active: AtomicUsize,
    next_conn: AtomicU64,
    /// Connections dropped without an answer because the refusal queue was
    /// full. Reported in the next `too-many-connections` record.
    dropped: AtomicU64,
    stop: AtomicBool,
}

impl Shared {
    /// Appends one record. False means the record is NOT on disk.
    fn record(&self, kind: &str, fields: &[(&str, String)]) -> bool {
        let borrowed: Vec<(&str, &str)> = fields.iter().map(|(k, v)| (*k, v.as_str())).collect();
        let mut log = self.log.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        if log.broken {
            return false;
        }
        match log.journal.append(kind, &borrowed) {
            Ok(_) => true,
            Err(e) => {
                log.broken = true;
                eprintln!("pukara-egress: the log cannot be written ({e}); every request is refused from now on");
                false
            }
        }
    }
}

/// Gives the connection slot back when the connection's thread ends.
struct Slot(Arc<Shared>);

impl Drop for Slot {
    fn drop(&mut self) {
        self.0.active.fetch_sub(1, Ordering::SeqCst);
    }
}

pub struct Proxy {
    listener: TcpListener,
    shared: Arc<Shared>,
}

impl Proxy {
    /// Binds the listener, opens and verifies the log, and writes the
    /// `start` record. Nothing is accepted before `run`.
    pub fn bind(listen: SocketAddr, config: Config) -> Result<Proxy, String> {
        if !cell_name_ok(&config.cell) {
            return Err(format!("cell name not allowed: {:?}", config.cell));
        }
        if config.limits.max_connections == 0 || config.limits.max_connections > MAX_CONNECTIONS_CEILING {
            return Err(format!("the connection cap must be from 1 to {MAX_CONNECTIONS_CEILING}"));
        }
        if !config.allow_dir.is_dir() {
            return Err(format!("the allow-list directory {} is not a directory", config.allow_dir.display()));
        }
        let listener = TcpListener::bind(listen).map_err(|e| format!("cannot listen on {listen}: {e}"))?;
        let local = listener.local_addr().map_err(|e| format!("cannot read the listening address: {e}"))?;
        let (journal, _) = Journal::open(&config.log).map_err(|e| format!("{}: {e}", config.log.display()))?;
        let shared = Arc::new(Shared {
            cell: config.cell,
            allow_dir: config.allow_dir,
            allow_internal: config.allow_internal,
            limits: config.limits,
            resolver: config.resolver,
            log: Mutex::new(Log { journal, broken: false }),
            active: AtomicUsize::new(0),
            next_conn: AtomicU64::new(1),
            dropped: AtomicU64::new(0),
            stop: AtomicBool::new(false),
        });
        let started = shared.record(
            "start",
            &[
                ("cell", shared.cell.clone()),
                ("listen", local.to_string()),
                ("allow_internal", shared.allow_internal.to_string()),
                ("max_connections", shared.limits.max_connections.to_string()),
            ],
        );
        if !started {
            return Err("the log cannot be written".to_string());
        }
        if shared.allow_internal {
            eprintln!("pukara-egress: {ALLOW_INTERNAL_WARNING}");
            let warning = [("cell", shared.cell.clone()), ("text", ALLOW_INTERNAL_WARNING.to_string())];
            if !shared.record("warning", &warning) {
                return Err("the log cannot be written".to_string());
            }
        }
        Ok(Proxy { listener, shared })
    }

    pub fn local_addr(&self) -> io::Result<SocketAddr> {
        self.listener.local_addr()
    }

    /// Confines the process with `unveil` and `pledge` (OpenBSD only) and
    /// writes the outcome into the log. To be called once, after `bind` and
    /// before `run`. An `Err` means the process must not go on.
    pub fn confine(&self) -> io::Result<Confined> {
        let result = (|| {
            let dir = self.shared.allow_dir.to_str().ok_or_else(|| {
                io::Error::new(io::ErrorKind::InvalidInput, "the allow-list directory is not UTF-8")
            })?;
            sandbox::unveil(dir, CONFINEMENT.unveil_allow_dir)?;
            sandbox::unveil_lock()?;
            sandbox::pledge(CONFINEMENT.pledge, None)
        })();
        let state = [("cell", self.shared.cell.clone()), ("state", sandbox::describe(&result))];
        if !self.shared.record("confinement", &state) {
            return Err(io::Error::other("the log cannot be written"));
        }
        result
    }

    /// Accepts connections until the process ends (or, in tests, until
    /// `Handle::shutdown`).
    pub fn run(self) -> io::Result<()> {
        let (refuse, refusals) = sync_channel::<(TcpStream, String)>(REFUSE_QUEUE);
        let shared = self.shared.clone();
        thread::Builder::new().name("refuser".to_string()).spawn(move || refuser(&shared, refusals))?;
        loop {
            let accepted = self.listener.accept();
            if self.shared.stop.load(Ordering::SeqCst) {
                return Ok(());
            }
            let (client, peer) = match accepted {
                Ok((client, peer)) => (client, peer.to_string()),
                Err(e) => {
                    // Out of descriptors, most likely. Wait, do not spin.
                    eprintln!("pukara-egress: accept: {e}");
                    thread::sleep(Duration::from_millis(50));
                    continue;
                }
            };
            // Only this thread adds to `active`, so check-then-add is sound.
            if self.shared.active.load(Ordering::SeqCst) >= self.shared.limits.max_connections {
                if refuse.try_send((client, peer)).is_err() {
                    self.shared.dropped.fetch_add(1, Ordering::SeqCst);
                }
                continue;
            }
            self.shared.active.fetch_add(1, Ordering::SeqCst);
            let conn = self.shared.next_conn.fetch_add(1, Ordering::SeqCst);
            let slot = Slot(self.shared.clone());
            let spawned = thread::Builder::new().name(format!("conn-{conn}")).spawn(move || {
                let slot = slot; // the whole slot moves in and is given back when the thread ends
                handle(&slot.0, conn, client, peer);
            });
            if let Err(e) = spawned {
                // The closure was dropped: the slot is free again and the
                // connection is closed without an answer.
                eprintln!("pukara-egress: cannot start a thread: {e}");
                let fields =
                    [("conn", conn.to_string()), ("cell", self.shared.cell.clone()), ("reason", "no-thread".to_string())];
                self.shared.record("fail", &fields);
            }
        }
    }

    /// Runs the proxy on a thread of its own. For tests.
    pub fn spawn(self) -> io::Result<Handle> {
        let addr = self.local_addr()?;
        let shared = self.shared.clone();
        let thread = thread::Builder::new().name("accept".to_string()).spawn(move || self.run())?;
        Ok(Handle { addr, shared, thread })
    }
}

/// A proxy running on a thread of this process. For tests.
pub struct Handle {
    addr: SocketAddr,
    shared: Arc<Shared>,
    thread: thread::JoinHandle<io::Result<()>>,
}

impl Handle {
    pub fn addr(&self) -> SocketAddr {
        self.addr
    }

    /// Tunnels and requests being served now.
    pub fn active(&self) -> usize {
        self.shared.active.load(Ordering::SeqCst)
    }

    /// Stops accepting and waits, for a bounded time, until every connection
    /// has ended and written its last record.
    pub fn shutdown(self) {
        self.shared.stop.store(true, Ordering::SeqCst);
        let _ = TcpStream::connect_timeout(&self.addr, Duration::from_secs(2));
        let _ = self.thread.join();
        let deadline = Instant::now() + Duration::from_secs(10);
        while self.shared.active.load(Ordering::SeqCst) > 0 && Instant::now() < deadline {
            thread::sleep(Duration::from_millis(10));
        }
    }
}

/// Answers the connections that came in above the cap. One thread and a
/// bounded queue, so that a flood costs a fixed amount.
fn refuser(shared: &Shared, refusals: Receiver<(TcpStream, String)>) {
    for (mut client, peer) in refusals {
        let dropped = shared.dropped.swap(0, Ordering::SeqCst);
        shared.record(
            "deny",
            &[
                ("cell", shared.cell.clone()),
                ("peer", peer),
                ("reason", "too-many-connections".to_string()),
                ("status", "503".to_string()),
                ("dropped", dropped.to_string()),
            ],
        );
        let _ = client.set_write_timeout(Some(REPLY_TIMEOUT));
        respond(&mut client, 503, "too-many-connections");
        drain_and_close(&client, DRAIN_TIMEOUT / 2);
    }
}

/// A request that is not served, and how it is answered and logged.
struct Refusal {
    /// "deny": a rule said no. "fail": the destination could not be reached.
    kind: &'static str,
    /// 0: no answer is written.
    status: u16,
    reason: &'static str,
    dest: Option<String>,
    addr: Option<String>,
    detail: Option<String>,
}

impl Refusal {
    fn new(kind: &'static str, status: u16, reason: &'static str) -> Refusal {
        Refusal { kind, status, reason, dest: None, addr: None, detail: None }
    }

    fn dest(mut self, dest: &str) -> Refusal {
        self.dest = Some(dest.to_string());
        self
    }

    fn addr(mut self, addr: String) -> Refusal {
        self.addr = Some(addr);
        self
    }

    fn detail(mut self, detail: String) -> Refusal {
        self.detail = Some(detail);
        self
    }
}

/// A request that passed every rule, with the connection made for it.
struct Granted {
    dest: String,
    addr: SocketAddr,
    upstream: TcpStream,
    /// Bytes the cell sent behind the request head.
    rest: Vec<u8>,
    /// Addresses of the name that were dropped as internal.
    skipped: Vec<String>,
}

/// Sorts the addresses of one name into those the proxy may connect to and
/// those it drops, each of the latter with its reason. The port is always
/// the one that was asked for and listed, whatever the resolver returned.
/// `allow_internal` (tests only) lets everything through.
pub fn vet(candidates: &[SocketAddr], port: u16, allow_internal: bool) -> (Vec<SocketAddr>, Vec<String>) {
    let mut vetted: Vec<SocketAddr> = Vec::new();
    let mut skipped: Vec<String> = Vec::new();
    for candidate in candidates {
        let candidate = SocketAddr::new(candidate.ip(), port);
        let class = if allow_internal { AddrClass::Public } else { classify(candidate.ip()) };
        match class {
            AddrClass::Public if !vetted.contains(&candidate) => vetted.push(candidate),
            AddrClass::Public => {}
            AddrClass::Internal(why) => skipped.push(format!("{candidate}={why}")),
        }
    }
    (vetted, skipped)
}

fn decide(shared: &Shared, client: &mut TcpStream) -> Result<Granted, Refusal> {
    let head = read_head(client, MAX_HEAD_BYTES, shared.limits.head_timeout).map_err(|e| match e {
        HeadError::Empty => Refusal::new("deny", 0, "no-request"),
        HeadError::Incomplete => Refusal::new("deny", 400, "incomplete-request"),
        HeadError::Timeout => Refusal::new("deny", 408, "request-timeout"),
        HeadError::TooLarge => Refusal::new("deny", 431, "request-too-large"),
        HeadError::BadByte => {
            Refusal::new("deny", 400, "bad-request").detail("byte outside an HTTP head".to_string())
        }
        HeadError::Io(kind) => Refusal::new("deny", 0, "read-error").detail(format!("{kind:?}")),
    })?;
    let dest = parse_request(&head.text).map_err(|e| match e {
        RequestError::BadSyntax(why) => Refusal::new("deny", 400, "bad-request").detail(why.to_string()),
        RequestError::MethodNotAllowed(method) => Refusal::new("deny", 405, "method-not-allowed").detail(method),
    })?;
    let dest_text = dest.to_string();

    // Read again for every connection: the broker's worker replaces the file.
    let list = allow::load(&shared.allow_dir, &shared.cell)
        .map_err(|e| Refusal::new("deny", 403, e.reason()).dest(&dest_text).detail(e.to_string()))?;
    if !list.contains(&dest) {
        return Err(Refusal::new("deny", 403, "not-listed").dest(&dest_text));
    }

    let mut candidates = match &dest.host {
        Host::Ip(ip) => vec![SocketAddr::new(*ip, dest.port)],
        Host::Name(name) => (shared.resolver)(name, dest.port).map_err(|e| {
            Refusal::new("fail", 502, "resolve-failed").dest(&dest_text).detail(format!("{:?}", e.kind()))
        })?,
    };
    candidates.truncate(MAX_RESOLVED_ADDRS);
    if candidates.is_empty() {
        return Err(Refusal::new("fail", 502, "resolve-failed").dest(&dest_text).detail("no address".to_string()));
    }

    let (vetted, skipped) = vet(&candidates, dest.port, shared.allow_internal);
    if vetted.is_empty() {
        return Err(Refusal::new("deny", 403, "internal-address").dest(&dest_text).addr(skipped.join(",")));
    }

    // Connect to an address that was checked. The name is not used again,
    // so a second, different answer from the DNS cannot matter.
    let deadline = Instant::now() + shared.limits.connect_timeout;
    let mut errors: Vec<String> = Vec::new();
    for (index, addr) in vetted.iter().enumerate() {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            errors.push(format!("{addr}=not-tried"));
            continue;
        }
        let share = (left / (vetted.len() - index) as u32).max(Duration::from_millis(1));
        match TcpStream::connect_timeout(addr, share) {
            Ok(upstream) => {
                return Ok(Granted { dest: dest_text, addr: *addr, upstream, rest: head.rest, skipped });
            }
            Err(e) => errors.push(format!("{addr}={:?}", e.kind())),
        }
    }
    Err(Refusal::new("fail", 502, "connect-failed").dest(&dest_text).addr(errors.join(",")))
}

fn handle(shared: &Shared, conn: u64, mut client: TcpStream, peer: String) {
    let started = Instant::now();
    let _ = client.set_write_timeout(Some(REPLY_TIMEOUT));
    let _ = client.set_nodelay(true);
    let mut fields: Vec<(&str, String)> =
        vec![("conn", conn.to_string()), ("cell", shared.cell.clone()), ("peer", peer)];

    let granted = match decide(shared, &mut client) {
        Ok(granted) => granted,
        Err(refusal) => {
            if let Some(dest) = refusal.dest {
                fields.push(("dest", dest));
            }
            if let Some(addr) = refusal.addr {
                fields.push(("addr", addr));
            }
            fields.push(("reason", refusal.reason.to_string()));
            fields.push(("status", refusal.status.to_string()));
            if let Some(detail) = refusal.detail {
                fields.push(("detail", detail));
            }
            shared.record(refusal.kind, &fields);
            if refusal.status != 0 {
                respond(&mut client, refusal.status, refusal.reason);
                drain_and_close(&client, DRAIN_TIMEOUT);
            }
            return;
        }
    };

    fields.push(("dest", granted.dest));
    fields.push(("addr", granted.addr.to_string()));
    let mut allow_fields = fields.clone();
    if !granted.skipped.is_empty() {
        allow_fields.push(("skipped", granted.skipped.join(",")));
    }
    // The record is on disk before one byte of the cell's goes out.
    if !shared.record("allow", &allow_fields) {
        respond(&mut client, 500, "log-unavailable");
        drain_and_close(&client, DRAIN_TIMEOUT);
        return;
    }

    let _ = granted.upstream.set_nodelay(true);
    let outcome = if client.write_all(b"HTTP/1.1 200 Connection established\r\n\r\n").is_err() {
        Relayed { up: 0, down: 0, why: "client-gone" }
    } else {
        relay(&client, &granted.upstream, &granted.rest, shared.limits.idle_timeout)
    };
    fields.push(("up", outcome.up.to_string()));
    fields.push(("down", outcome.down.to_string()));
    fields.push(("ms", started.elapsed().as_millis().to_string()));
    fields.push(("why", outcome.why.to_string()));
    shared.record("close", &fields);
}

fn respond(client: &mut TcpStream, status: u16, reason: &str) {
    let phrase = match status {
        400 => "Bad Request",
        403 => "Forbidden",
        405 => "Method Not Allowed",
        408 => "Request Timeout",
        431 => "Request Header Fields Too Large",
        502 => "Bad Gateway",
        503 => "Service Unavailable",
        _ => "Internal Server Error",
    };
    let allow = if status == 405 { "Allow: CONNECT\r\n" } else { "" };
    let body = format!("pukara-egress: {reason}\n");
    let text = format!(
        "HTTP/1.1 {status} {phrase}\r\n{allow}Content-Type: text/plain\r\n\
         Content-Length: {}\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    let _ = client.write_all(text.as_bytes());
}

/// Ends our side and reads what the peer still sends, within bounds. A
/// socket closed with unread bytes answers with a reset, and a reset can
/// reach the peer before it has read the refusal.
fn drain_and_close(client: &TcpStream, timeout: Duration) {
    let _ = client.shutdown(Shutdown::Write);
    let deadline = Instant::now() + timeout;
    let mut sink = [0u8; 4096];
    let mut total = 0usize;
    let mut reader = client;
    while total < DRAIN_BYTES {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() || client.set_read_timeout(Some(left)).is_err() {
            break;
        }
        match reader.read(&mut sink) {
            Ok(0) | Err(_) => break,
            Ok(n) => total += n,
        }
    }
}

/// How a tunnel ended.
#[derive(Debug)]
pub struct Relayed {
    /// Bytes from the cell to the destination.
    pub up: u64,
    /// Bytes from the destination to the cell.
    pub down: u64,
    /// "eof", "idle", "error" or "client-gone".
    pub why: &'static str,
}

const WHY_EOF: u8 = 0;
const WHY_IDLE: u8 = 1;
const WHY_ERROR: u8 = 2;

struct RelayState {
    started: Instant,
    /// Milliseconds after `started` at which a byte last moved.
    last_moved: AtomicU64,
    idle: Duration,
    why: AtomicU8,
}

impl RelayState {
    fn touch(&self) {
        self.last_moved.store(self.started.elapsed().as_millis() as u64, Ordering::SeqCst);
    }

    fn idle_for(&self) -> Duration {
        let now = self.started.elapsed().as_millis() as u64;
        Duration::from_millis(now.saturating_sub(self.last_moved.load(Ordering::SeqCst)))
    }

    /// Records why the tunnel ends (the first reason wins) and wakes the
    /// other direction by shutting both sockets.
    fn end(&self, why: u8, a: &TcpStream, b: &TcpStream) {
        let _ = self.why.compare_exchange(WHY_EOF, why, Ordering::SeqCst, Ordering::SeqCst);
        let _ = a.shutdown(Shutdown::Both);
        let _ = b.shutdown(Shutdown::Both);
    }
}

/// Copies bytes both ways until both sides have ended, an error occurs, or
/// nothing has moved in either direction for `idle`.
fn relay(client: &TcpStream, upstream: &TcpStream, rest: &[u8], idle: Duration) -> Relayed {
    let state =
        RelayState { started: Instant::now(), last_moved: AtomicU64::new(0), idle, why: AtomicU8::new(WHY_EOF) };
    let up = AtomicU64::new(0);
    let down = AtomicU64::new(0);
    // A read wakes at least this often to look at the idle clock.
    let tick = idle.min(Duration::from_millis(500)).max(Duration::from_millis(1));
    for stream in [client, upstream] {
        let _ = stream.set_read_timeout(Some(tick));
        let _ = stream.set_write_timeout(Some(idle.max(Duration::from_millis(1))));
    }

    let mut early = upstream;
    if !rest.is_empty() {
        if early.write_all(rest).is_ok() {
            up.fetch_add(rest.len() as u64, Ordering::SeqCst);
        } else {
            state.end(WHY_ERROR, client, upstream);
        }
    }

    thread::scope(|scope| {
        scope.spawn(|| pump(upstream, client, &down, &state));
        pump(client, upstream, &up, &state);
    });

    let why = match state.why.load(Ordering::SeqCst) {
        WHY_EOF => "eof",
        WHY_IDLE => "idle",
        _ => "error",
    };
    Relayed { up: up.load(Ordering::SeqCst), down: down.load(Ordering::SeqCst), why }
}

fn pump(from: &TcpStream, to: &TcpStream, count: &AtomicU64, state: &RelayState) {
    let mut buffer = vec![0u8; RELAY_BUFFER];
    let (mut reader, mut writer) = (from, to);
    loop {
        match reader.read(&mut buffer) {
            Ok(0) => {
                // This direction is done; the other may still carry data.
                let _ = to.shutdown(Shutdown::Write);
                return;
            }
            Ok(n) => {
                if let Err(e) = writer.write_all(&buffer[..n]) {
                    let timed_out = matches!(e.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut);
                    state.end(if timed_out { WHY_IDLE } else { WHY_ERROR }, from, to);
                    return;
                }
                count.fetch_add(n as u64, Ordering::SeqCst);
                state.touch();
            }
            Err(e) if matches!(e.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut) => {
                if state.idle_for() >= state.idle {
                    state.end(WHY_IDLE, from, to);
                    return;
                }
            }
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            Err(_) => {
                state.end(WHY_ERROR, from, to);
                return;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_checked_addresses_are_kept() {
        let candidates: Vec<SocketAddr> = [
            "10.0.0.1:443",
            "93.184.216.34:443",
            "[::ffff:127.0.0.1]:443",
            "[2606:4700:4700::1111]:443",
            "93.184.216.34:443",
            "169.254.169.254:443",
            "[fe80::1]:443",
        ]
        .iter()
        .map(|text| text.parse().unwrap())
        .collect();
        let (vetted, skipped) = vet(&candidates, 443, false);
        assert_eq!(vetted, vec!["93.184.216.34:443".parse().unwrap(), "[2606:4700:4700::1111]:443".parse().unwrap()]);
        assert_eq!(
            skipped,
            vec![
                "10.0.0.1:443=private",
                "[::ffff:127.0.0.1]:443=loopback",
                "169.254.169.254:443=link-local",
                "[fe80::1]:443=link-local"
            ]
        );
        // A resolver cannot move the request to another port.
        let (vetted, _) = vet(&["93.184.216.34:22".parse().unwrap()], 443, false);
        assert_eq!(vetted, vec!["93.184.216.34:443".parse().unwrap()]);
        // The switch for tests lets everything through.
        let (vetted, skipped) = vet(&candidates, 443, true);
        assert_eq!((vetted.len(), skipped.len()), (6, 0));
    }
}
