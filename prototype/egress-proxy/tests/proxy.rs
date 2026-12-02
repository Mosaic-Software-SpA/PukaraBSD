// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The proxy from the outside: a real listener on 127.0.0.1, a real client.
//! Every test has its own directory and its own ports (bound as port 0).
//! Nothing here leaves the loopback interface.

use pukara_common::journal::{self, Record};
use pukara_egress::cli;
use pukara_egress::limits::{Limits, MAX_HEAD_BYTES};
use pukara_egress::proxy::{system_resolver, Config, Handle, Proxy, Resolver};
use pukara_egress::request::read_head;
use pukara_egress::tools;
use std::fs;
use std::io::{self, Read, Write};
use std::net::{Shutdown, SocketAddr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

const CELL: &str = "cell-a";
const WAIT: Duration = Duration::from_secs(10);

fn scratch(name: &str) -> PathBuf {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let n = NEXT.fetch_add(1, Ordering::SeqCst);
    let dir = std::env::temp_dir().join(format!("pukara-egress-{}-{}-{}", name, std::process::id(), n));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(dir.join("allow")).unwrap();
    dir
}

fn test_limits() -> Limits {
    Limits {
        head_timeout: Duration::from_secs(3),
        connect_timeout: Duration::from_secs(3),
        idle_timeout: Duration::from_secs(5),
        max_connections: 16,
    }
}

/// A listener on 127.0.0.1 that sends every byte back.
fn echo_listener() -> SocketAddr {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    thread::spawn(move || tools::echo_serve(listener));
    addr
}

/// A port on 127.0.0.1 where nothing listens.
fn closed_port() -> SocketAddr {
    TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap()
}

struct Fixture {
    dir: PathBuf,
    log: PathBuf,
    handle: Handle,
}

impl Fixture {
    fn config(dir: &std::path::Path, allow_internal: bool, limits: Limits, resolver: Resolver) -> Config {
        Config {
            cell: CELL.to_string(),
            allow_dir: dir.join("allow"),
            log: dir.join("egress.log"),
            allow_internal,
            limits,
            resolver,
        }
    }

    fn start_with(name: &str, allow: Option<&str>, allow_internal: bool, limits: Limits, resolver: Resolver) -> Fixture {
        let dir = scratch(name);
        if let Some(text) = allow {
            fs::write(dir.join("allow").join(format!("{CELL}.allow")), text).unwrap();
        }
        let config = Fixture::config(&dir, allow_internal, limits, resolver);
        let log = config.log.clone();
        let proxy = Proxy::bind("127.0.0.1:0".parse().unwrap(), config).unwrap();
        Fixture { dir, log, handle: proxy.spawn().unwrap() }
    }

    fn start(name: &str, allow: Option<&str>, allow_internal: bool) -> Fixture {
        Fixture::start_with(name, allow, allow_internal, test_limits(), system_resolver())
    }

    /// Replaces the allow-list the way the broker's worker does: a new file
    /// under another name, then a rename over the old one.
    fn set_allow(&self, text: &str) {
        let dir = self.dir.join("allow");
        let temp = dir.join(format!(".{CELL}.allow.new"));
        fs::write(&temp, text).unwrap();
        fs::rename(&temp, dir.join(format!("{CELL}.allow"))).unwrap();
    }

    /// Sends `raw` and returns the stream, the status and what came behind
    /// the head of the answer.
    fn send(&self, raw: &[u8]) -> (TcpStream, u16, Vec<u8>) {
        let mut stream = TcpStream::connect_timeout(&self.handle.addr(), WAIT).unwrap();
        stream.set_write_timeout(Some(WAIT)).unwrap();
        // The proxy may answer and stop reading before all of `raw` is out.
        let _ = stream.write_all(raw);
        let (status, rest) = read_answer(&mut stream);
        (stream, status, rest)
    }

    fn connect(&self, target: &str) -> (TcpStream, u16) {
        let (stream, status, _) = self.send(format!("CONNECT {target} HTTP/1.1\r\nHost: {target}\r\n\r\n").as_bytes());
        (stream, status)
    }

    /// Stops the proxy, checks the chain of its log and returns the records.
    fn finish(self) -> Vec<Record> {
        self.handle.shutdown();
        let records = journal::verify(&self.log).expect("the log must verify");
        let _ = fs::remove_dir_all(&self.dir);
        records
    }
}

fn read_answer(stream: &mut TcpStream) -> (u16, Vec<u8>) {
    let head = read_head(stream, MAX_HEAD_BYTES, WAIT).expect("an answer from the proxy");
    let line = head.text.split("\r\n").next().unwrap().to_string();
    assert!(line.starts_with("HTTP/1.1 "), "{line}");
    (line.split(' ').nth(1).unwrap().parse().unwrap(), head.rest)
}

/// Writes `text` into an open tunnel and reads the same number of bytes back.
fn round_trip(stream: &mut TcpStream, text: &[u8]) -> Vec<u8> {
    stream.set_read_timeout(Some(WAIT)).unwrap();
    stream.write_all(text).unwrap();
    let mut back = vec![0u8; text.len()];
    stream.read_exact(&mut back).unwrap();
    back
}

fn has(records: &[Record], kind: &str, reason: &str) -> bool {
    records.iter().any(|r| r.kind == kind && r.get("reason") == Some(reason))
}

fn wait_until(what: &str, mut done: impl FnMut() -> bool) {
    let deadline = Instant::now() + WAIT;
    while !done() {
        assert!(Instant::now() < deadline, "timed out waiting until {what}");
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn listed_destination_is_relayed_end_to_end() {
    let echo = echo_listener();
    let fx = Fixture::start("relay", Some(&format!("# test\n{echo}\n")), true);
    let (mut stream, status) = fx.connect(&echo.to_string());
    assert_eq!(status, 200);
    assert_eq!(round_trip(&mut stream, b"hello through the tunnel"), b"hello through the tunnel");
    let big: Vec<u8> = (0..200_000u32).map(|i| (i % 251) as u8).collect();
    assert_eq!(round_trip(&mut stream, &big), big);
    // Half-close: the echo side sees the end, answers with its own, and the
    // tunnel is done.
    stream.shutdown(Shutdown::Write).unwrap();
    let mut tail = Vec::new();
    stream.read_to_end(&mut tail).unwrap();
    assert!(tail.is_empty());

    let records = fx.finish();
    let allow = records.iter().find(|r| r.kind == "allow").expect("an allow record");
    assert_eq!(allow.get("cell"), Some(CELL));
    assert_eq!(allow.get("dest"), Some(echo.to_string().as_str()));
    assert_eq!(allow.get("addr"), Some(echo.to_string().as_str()));
    let close = records.iter().find(|r| r.kind == "close").expect("a close record");
    let sent = (24 + big.len()).to_string();
    assert_eq!(close.get("up"), Some(sent.as_str()));
    assert_eq!(close.get("down"), Some(sent.as_str()));
    assert_eq!(close.get("why"), Some("eof"));
    assert_eq!(close.get("conn"), allow.get("conn"));
    assert!(close.get("ms").unwrap().parse::<u64>().is_ok());
    // The loud warning about the test switch is in the log as well.
    assert!(records.iter().any(|r| r.kind == "warning" && r.get("text").unwrap().contains("--allow-internal")));
    assert_eq!(records[0].kind, "start");
    assert_eq!(records[0].get("allow_internal"), Some("true"));
}

#[test]
fn loopback_is_refused_without_the_test_switch() {
    let echo = echo_listener();
    // The destination is on the list, as a literal and under a name.
    let resolver: Resolver = Arc::new(move |_: &str, _: u16| Ok(vec![echo]));
    let list = format!("{echo}\nlisted.test:{}\n", echo.port());
    let fx = Fixture::start_with("loopback", Some(&list), false, test_limits(), resolver);
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    assert_eq!(fx.connect(&format!("listed.test:{}", echo.port())).1, 403);
    let records = fx.finish();
    let denials: Vec<&Record> = records.iter().filter(|r| r.get("reason") == Some("internal-address")).collect();
    assert_eq!(denials.len(), 2);
    for denial in denials {
        assert_eq!(denial.kind, "deny");
        assert_eq!(denial.get("addr"), Some(format!("{echo}=loopback").as_str()));
    }
    assert!(!records.iter().any(|r| r.kind == "allow" || r.kind == "warning"));
    assert_eq!(records[0].get("allow_internal"), Some("false"));
}

#[test]
fn unlisted_destination_is_refused_403() {
    let echo = echo_listener();
    let other = echo_listener();
    let fx = Fixture::start("unlisted", Some(&format!("{echo}\nlisted.example:443\n")), true);
    // Another port on a listed host, another host, a longer and a shorter
    // name, and a name that is only a prefix match.
    for target in [
        other.to_string(),
        format!("127.0.0.2:{}", echo.port()),
        "unlisted.example:443".to_string(),
        "listed.example:80".to_string(),
        "sub.listed.example:443".to_string(),
        "example:443".to_string(),
        "listed.example.evil.test:443".to_string(),
    ] {
        assert_eq!(fx.connect(&target).1, 403, "{target}");
    }
    assert_eq!(fx.connect(&echo.to_string()).1, 200);
    let records = fx.finish();
    assert_eq!(records.iter().filter(|r| r.kind == "deny" && r.get("reason") == Some("not-listed")).count(), 7);
    assert!(records.iter().any(|r| r.get("reason") == Some("not-listed")
        && r.get("dest") == Some("unlisted.example:443")
        && r.get("status") == Some("403")
        && r.get("cell") == Some(CELL)));
}

#[test]
fn an_address_literal_must_itself_be_listed() {
    let echo = echo_listener();
    let calls = Arc::new(AtomicUsize::new(0));
    let counted = calls.clone();
    let resolver: Resolver = Arc::new(move |name: &str, _: u16| {
        counted.fetch_add(1, Ordering::SeqCst);
        if name == "echo.test" {
            Ok(vec![echo])
        } else {
            Err(io::Error::new(io::ErrorKind::NotFound, "no such name"))
        }
    });
    let list = format!("echo.test:{}\n", echo.port());
    let fx = Fixture::start_with("literal", Some(&list), true, test_limits(), resolver);
    // The name is listed and resolves to 127.0.0.1; the address is not listed.
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    assert_eq!(calls.load(Ordering::SeqCst), 0, "a refused request must not reach the resolver");
    // The name works, in any case of letters, and is resolved exactly once:
    // the proxy connects to the address it checked, not to the name again.
    let (mut stream, status) = fx.connect(&format!("ECHO.Test:{}", echo.port()));
    assert_eq!(status, 200);
    assert_eq!(round_trip(&mut stream, b"ping"), b"ping");
    assert_eq!(calls.load(Ordering::SeqCst), 1);
    drop(stream);
    let records = fx.finish();
    let allow = records.iter().find(|r| r.kind == "allow").unwrap();
    assert_eq!(allow.get("dest"), Some(format!("echo.test:{}", echo.port()).as_str()));
    assert_eq!(allow.get("addr"), Some(echo.to_string().as_str()));
    assert!(has(&records, "deny", "not-listed"));
}

#[test]
fn other_methods_are_refused_405() {
    let fx = Fixture::start("methods", Some("listed.example:443\n"), false);
    for raw in [
        &b"GET / HTTP/1.1\r\nHost: listed.example\r\n\r\n"[..],
        b"GET http://listed.example:443/ HTTP/1.1\r\n\r\n",
        b"POST listed.example:443 HTTP/1.1\r\nContent-Length: 0\r\n\r\n",
        b"OPTIONS * HTTP/1.1\r\n\r\n",
    ] {
        assert_eq!(fx.send(raw).1, 405);
    }
    let records = fx.finish();
    assert_eq!(records.iter().filter(|r| r.get("reason") == Some("method-not-allowed")).count(), 4);
    assert!(records.iter().any(|r| r.get("detail") == Some("GET")));
}

#[test]
fn garbage_is_refused_400() {
    let fx = Fixture::start("garbage", Some("listed.example:443\n"), false);
    for raw in [
        &b"\x16\x03\x01\x02\x00\x01\x00\x01\xfc\x03\x03 a TLS hello sent to the proxy itself"[..],
        b"hello there\r\n\r\n",
        b"CONNECT nonsense HTTP/1.1\r\n\r\n",
        b"CONNECT listed.example:443 HTTP/9.9\r\n\r\n",
        b"CONNECT listed.example:443\r\n\r\n",
        b"connect listed.example:443 HTTP/1.1\r\n\r\n",
        b"CONNECT *.example:443 HTTP/1.1\r\n\r\n",
        b"CONNECT 127.1:80 HTTP/1.1\r\n\r\n",
        b"CONNECT 2130706433:80 HTTP/1.1\r\n\r\n",
        b"CONNECT listed.example:443 HTTP/1.1\nHost: x\n\n\r\n\r\n",
        b"\r\n\r\n",
        b"CONNECT listed.example:443 HTTP/1.1\0\r\n\r\n",
    ] {
        assert_eq!(fx.send(raw).1, 400, "{:?}", String::from_utf8_lossy(raw));
    }
    // A head that stops in the middle, with the sending side closed.
    let mut stream = TcpStream::connect(fx.handle.addr()).unwrap();
    stream.write_all(b"CONNECT listed.example:443 HTTP/1.1\r\n").unwrap();
    stream.shutdown(Shutdown::Write).unwrap();
    assert_eq!(read_answer(&mut stream).0, 400);
    // A peer that connects and says nothing gets no answer, and a record.
    drop(TcpStream::connect(fx.handle.addr()).unwrap());
    wait_until("the silent connection is logged", || {
        journal::verify(&fx.log).map(|r| has(&r, "deny", "no-request")).unwrap_or(false)
    });
    let records = fx.finish();
    assert_eq!(records.iter().filter(|r| r.get("reason") == Some("bad-request")).count(), 12);
    assert!(has(&records, "deny", "incomplete-request"));
    assert!(!records.iter().any(|r| r.kind == "allow"));
}

#[test]
fn an_oversized_head_is_refused() {
    let fx = Fixture::start("oversized", Some("listed.example:443\n"), false);
    let mut raw = b"CONNECT listed.example:443 HTTP/1.1\r\nX-Padding: ".to_vec();
    raw.extend(std::iter::repeat(b'a').take(MAX_HEAD_BYTES + 2000));
    assert_eq!(fx.send(&raw).1, 431);
    // Complete, but longer than the cap.
    raw.extend_from_slice(b"\r\n\r\n");
    assert_eq!(fx.send(&raw).1, 431);
    // The longest head that is accepted is refused for another reason.
    let mut fits = b"CONNECT unlisted.example:443 HTTP/1.1\r\nX-Padding: ".to_vec();
    fits.extend(std::iter::repeat(b'a').take(MAX_HEAD_BYTES - fits.len() - 4));
    fits.extend_from_slice(b"\r\n\r\n");
    assert_eq!(fits.len(), MAX_HEAD_BYTES);
    assert_eq!(fx.send(&fits).1, 403);
    let records = fx.finish();
    assert_eq!(records.iter().filter(|r| r.get("reason") == Some("request-too-large")).count(), 2);
}

#[test]
fn a_slow_head_is_refused() {
    let limits = Limits { head_timeout: Duration::from_millis(300), ..test_limits() };
    let fx = Fixture::start_with("slow", Some("listed.example:443\n"), false, limits, system_resolver());
    let mut stream = TcpStream::connect(fx.handle.addr()).unwrap();
    stream.write_all(b"CONNECT listed.exam").unwrap();
    assert_eq!(read_answer(&mut stream).0, 408);
    let records = fx.finish();
    assert!(has(&records, "deny", "request-timeout"));
}

#[test]
fn a_malformed_list_denies_everything() {
    let echo = echo_listener();
    // The first line is valid and would allow the echo listener.
    let fx = Fixture::start("malformed", Some(&format!("{echo}\n*.example.com:443\n")), true);
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    for bad in [
        format!("{echo}\nnot a destination\n"),
        format!("{echo}\r\n"),
        format!("{echo}\nUPPER.example:443\n"),
        format!("{echo} # comment on the same line\n"),
        format!("{echo}\nexample.com:99999\n"),
    ] {
        fx.set_allow(&bad);
        assert_eq!(fx.connect(&echo.to_string()).1, 403, "{bad:?}");
    }
    // Repaired, it allows again, with no restart.
    fx.set_allow(&format!("{echo}\n"));
    assert_eq!(fx.connect(&echo.to_string()).1, 200);
    let records = fx.finish();
    let malformed: Vec<&Record> = records.iter().filter(|r| r.get("reason") == Some("allow-list-malformed")).collect();
    assert_eq!(malformed.len(), 6);
    assert_eq!(malformed[0].get("detail"), Some("line 2: host name has a character outside a-z, 0-9, '-' and '.'"));
}

#[test]
fn a_missing_or_unusable_list_denies_everything() {
    let echo = echo_listener();
    let fx = Fixture::start("missing", None, true);
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    // A directory where the file should be.
    let path = fx.dir.join("allow").join(format!("{CELL}.allow"));
    fs::create_dir(&path).unwrap();
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    fs::remove_dir(&path).unwrap();
    // The list of another cell does not count.
    fs::write(fx.dir.join("allow").join("cell-b.allow"), format!("{echo}\n")).unwrap();
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    // An empty list is a valid list that allows nothing.
    fx.set_allow("");
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    let records = fx.finish();
    assert_eq!(records.iter().filter(|r| r.get("reason") == Some("allow-list-missing")).count(), 2);
    assert!(has(&records, "deny", "allow-list-not-a-file") || has(&records, "deny", "allow-list-unreadable"));
    assert!(has(&records, "deny", "not-listed"));
    assert!(!records.iter().any(|r| r.kind == "allow"));
}

#[test]
fn a_removed_line_is_refused_without_a_restart() {
    let echo = echo_listener();
    let fx = Fixture::start("removed", Some(&format!("{echo}\nkept.example:443\n")), true);
    let (mut first, status) = fx.connect(&echo.to_string());
    assert_eq!(status, 200);
    fx.set_allow("kept.example:443\n");
    assert_eq!(fx.connect(&echo.to_string()).1, 403);
    // Stated limit: a tunnel that is already open is not cut.
    assert_eq!(round_trip(&mut first, b"still open"), b"still open");
    fx.set_allow(&format!("kept.example:443\n{echo}\n"));
    assert_eq!(fx.connect(&echo.to_string()).1, 200);
    drop(first);
    let records = fx.finish();
    let kinds: Vec<&str> =
        records.iter().filter(|r| r.kind == "allow" || r.kind == "deny").map(|r| r.kind.as_str()).collect();
    assert_eq!(kinds, ["allow", "deny", "allow"]);
}

#[test]
fn the_connection_cap_answers_503() {
    let echo = echo_listener();
    let limits = Limits { max_connections: 2, ..test_limits() };
    let fx = Fixture::start_with("cap", Some(&format!("{echo}\n")), true, limits, system_resolver());
    let (mut one, status_one) = fx.connect(&echo.to_string());
    let (two, status_two) = fx.connect(&echo.to_string());
    assert_eq!((status_one, status_two), (200, 200));
    assert_eq!(fx.handle.active(), 2);
    assert_eq!(fx.connect(&echo.to_string()).1, 503);
    assert_eq!(fx.connect("unlisted.example:443").1, 503);
    // The tunnels that are open are not disturbed, and a freed slot is used.
    assert_eq!(round_trip(&mut one, b"ping"), b"ping");
    drop(two);
    wait_until("a slot is free", || fx.handle.active() < 2);
    let (mut three, status_three) = fx.connect(&echo.to_string());
    assert_eq!(status_three, 200);
    assert_eq!(round_trip(&mut three, b"pong"), b"pong");
    drop((one, three));
    let records = fx.finish();
    let refused: Vec<&Record> = records.iter().filter(|r| r.get("reason") == Some("too-many-connections")).collect();
    assert_eq!(refused.len(), 2);
    assert_eq!(refused[0].get("status"), Some("503"));
    assert_eq!(records.iter().filter(|r| r.kind == "allow").count(), 3);
    assert_eq!(records.iter().filter(|r| r.kind == "close").count(), 3);
}

#[test]
fn an_idle_tunnel_is_closed() {
    let echo = echo_listener();
    let limits = Limits { idle_timeout: Duration::from_millis(300), ..test_limits() };
    let fx = Fixture::start_with("idle", Some(&format!("{echo}\n")), true, limits, system_resolver());
    let (mut stream, status) = fx.connect(&echo.to_string());
    assert_eq!(status, 200);
    assert_eq!(round_trip(&mut stream, b"ping"), b"ping");
    let waited = Instant::now();
    let mut tail = Vec::new();
    let _ = stream.read_to_end(&mut tail); // returns when the proxy closes
    assert!(tail.is_empty());
    assert!(waited.elapsed() >= Duration::from_millis(250), "closed too early: {:?}", waited.elapsed());
    assert!(waited.elapsed() < Duration::from_secs(5), "closed too late: {:?}", waited.elapsed());
    let records = fx.finish();
    let close = records.iter().find(|r| r.kind == "close").unwrap();
    assert_eq!(close.get("why"), Some("idle"));
    assert_eq!((close.get("up"), close.get("down")), (Some("4"), Some("4")));
}

#[test]
fn failures_to_resolve_or_connect_answer_502() {
    let closed = closed_port();
    let resolver: Resolver = Arc::new(move |name: &str, _: u16| match name {
        "nowhere.test" => Ok(Vec::new()),
        "closed.test" => Ok(vec![closed]),
        _ => Err(io::Error::new(io::ErrorKind::NotFound, "no such name")),
    });
    let list = format!("{closed}\nunknown.test:443\nnowhere.test:443\nclosed.test:{}\n", closed.port());
    let fx = Fixture::start_with("unreachable", Some(&list), true, test_limits(), resolver);
    assert_eq!(fx.connect(&closed.to_string()).1, 502);
    assert_eq!(fx.connect("unknown.test:443").1, 502);
    assert_eq!(fx.connect("nowhere.test:443").1, 502);
    assert_eq!(fx.connect(&format!("closed.test:{}", closed.port())).1, 502);
    let records = fx.finish();
    assert_eq!(records.iter().filter(|r| r.kind == "fail" && r.get("reason") == Some("resolve-failed")).count(), 2);
    let failed: Vec<&Record> = records.iter().filter(|r| r.get("reason") == Some("connect-failed")).collect();
    assert_eq!(failed.len(), 2);
    assert_eq!(failed[0].get("addr"), Some(format!("{closed}=ConnectionRefused").as_str()));
    assert!(!records.iter().any(|r| r.kind == "allow"));
}

#[test]
fn bytes_sent_behind_the_head_reach_the_destination() {
    let echo = echo_listener();
    let fx = Fixture::start("early", Some(&format!("{echo}\n")), true);
    let raw = format!("CONNECT {echo} HTTP/1.1\r\n\r\n\x16\x03\x01early bytes");
    let (mut stream, status, mut back) = fx.send(raw.as_bytes());
    assert_eq!(status, 200);
    stream.set_read_timeout(Some(WAIT)).unwrap();
    let expected = b"\x16\x03\x01early bytes";
    let mut piece = [0u8; 64];
    while back.len() < expected.len() {
        let n = stream.read(&mut piece).unwrap();
        assert!(n > 0);
        back.extend_from_slice(&piece[..n]);
    }
    assert_eq!(back, expected);
    drop(stream);
    fx.finish();
}

#[test]
fn the_log_verifies_and_holds_no_headers_and_no_data() {
    let echo = echo_listener();
    let fx = Fixture::start("log", Some(&format!("{echo}\n")), true);
    let request = format!(
        "CONNECT {echo} HTTP/1.1\r\nHost: {echo}\r\nProxy-Authorization: Basic c2VjcmV0LWNyZWRlbnRpYWw=\r\nX-Note: header-marker\r\n\r\n"
    );
    let (mut stream, status, _) = fx.send(request.as_bytes());
    assert_eq!(status, 200);
    assert_eq!(round_trip(&mut stream, b"payload-marker"), b"payload-marker");
    drop(stream);
    // The close record is written before the connection's slot is given back.
    wait_until("the tunnel is closed", || fx.handle.active() == 0);
    assert_eq!(fx.connect("unlisted.example:443").1, 403);
    assert_eq!(fx.send(b"GET /path-marker HTTP/1.1\r\nCookie: cookie-marker\r\n\r\n").1, 405);
    assert_eq!(fx.send(b"nonsense-marker\r\n\r\n").1, 400);
    wait_until("the refusals are done", || fx.handle.active() == 0);

    // While the proxy runs, a second writer on the same log is refused.
    let second = Fixture::config(&fx.dir, true, test_limits(), system_resolver());
    let refused = Proxy::bind("127.0.0.1:0".parse().unwrap(), second).err().expect("a second writer");
    assert!(refused.contains("in use"), "{refused}");

    let (dir, log) = (fx.dir.clone(), fx.log.clone());
    fx.handle.shutdown();
    let text = fs::read_to_string(&log).unwrap();
    for marker in ["c2VjcmV0", "header-marker", "payload-marker", "path-marker", "cookie-marker", "nonsense-marker"] {
        assert!(!text.contains(marker), "{marker} is in the log");
    }
    let records = journal::verify(&log).unwrap();
    let kinds: Vec<&str> = records.iter().map(|r| r.kind.as_str()).collect();
    assert_eq!(kinds, ["start", "warning", "allow", "close", "deny", "deny", "deny"]);
    assert!(has(&records, "deny", "not-listed") && has(&records, "deny", "method-not-allowed") && has(&records, "deny", "bad-request"));
    assert!(records.iter().all(|r| r.get("cell") == Some(CELL)));

    // `check` agrees, and a restarted proxy carries the same chain on.
    let log_arg = log.to_str().unwrap().to_string();
    assert_eq!(cli::run(&["check".to_string(), log_arg.clone()]), 0);
    let mut restarted = None;
    wait_until("the log is free again", || {
        restarted = Proxy::bind("127.0.0.1:0".parse().unwrap(), Fixture::config(&dir, false, test_limits(), system_resolver())).ok();
        restarted.is_some()
    });
    drop(restarted);
    let records = journal::verify(&log).unwrap();
    assert_eq!(records.len(), 8);
    assert_eq!((records[7].seq, records[7].kind.as_str()), (8, "start"));

    // One changed byte, or no log at all, and `check` fails.
    let mut bytes = fs::read(&log).unwrap();
    let middle = bytes.len() / 2;
    bytes[middle] ^= 1;
    fs::write(&log, &bytes).unwrap();
    assert_eq!(cli::run(&["check".to_string(), log_arg.clone()]), 1);
    fs::remove_file(&log).unwrap();
    assert_eq!(cli::run(&["check".to_string(), log_arg]), 1);
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn a_proxy_does_not_start_on_bad_settings() {
    let dir = scratch("settings");
    let bind = |change: &dyn Fn(&mut Config)| {
        let mut config = Fixture::config(&dir, false, test_limits(), system_resolver());
        change(&mut config);
        Proxy::bind("127.0.0.1:0".parse().unwrap(), config).err()
    };
    for name in ["", "../cell-a", "a/b", "Cell", "a.allow"] {
        assert!(bind(&|c| c.cell = name.to_string()).is_some(), "{name:?}");
    }
    assert!(bind(&|c| c.allow_dir = dir.join("no-such-directory")).is_some());
    assert!(bind(&|c| c.limits.max_connections = 0).is_some());
    assert!(bind(&|c| c.limits.max_connections = 100_000).is_some());
    // A log that does not verify is not appended to.
    fs::write(dir.join("egress.log"), "not a journal\n").unwrap();
    assert!(bind(&|_| {}).is_some());
    fs::remove_file(dir.join("egress.log")).unwrap();
    assert!(bind(&|_| {}).is_none());
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn the_probe_helper_reports_the_status() {
    let echo = echo_listener();
    let fx = Fixture::start("probe", Some(&format!("{echo}\n")), true);
    let allowed = tools::probe(fx.handle.addr(), &echo.to_string(), Some("through")).unwrap();
    assert_eq!((allowed.status, allowed.echoed), (200, Some(true)));
    assert_eq!(allowed.status_line, "HTTP/1.1 200 Connection established");
    let refused = tools::probe(fx.handle.addr(), "unlisted.example:443", Some("through")).unwrap();
    assert_eq!((refused.status, refused.echoed), (403, None));
    assert_eq!(refused.status_line, "HTTP/1.1 403 Forbidden");
    fx.finish();
}
