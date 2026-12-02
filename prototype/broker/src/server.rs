// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The socket, the line protocol and the confinement of the broker process.
//!
//! One connection carries one request line and one reply. A request line is
//! printable ASCII words separated by single spaces and ended by a newline;
//! anything else is refused before any word is looked at. A reply starts
//! with `ok` or `refused` and may be followed by more lines.

use crate::broker::{Broker, Code, Refusal};
use crate::ops;
use pukara_common::sandbox::{self, Confined};
use std::fs;
use std::io::{self, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

/// Longest request line, in bytes, the newline included.
pub const MAX_LINE: usize = 8 * 1024;

/// A client has this long to send its whole line, and the broker waits this
/// long for a client to take the reply.
pub const IO_TIMEOUT: Duration = Duration::from_secs(5);

/// The promises of the broker once it is set up. This string and the unveil
/// list in `confine` were written on Linux, where neither call exists. On
/// OpenBSD 8.0 `smoke.sh` runs with them and no violation; whether each one
/// is needed has not been tried.
///
/// `stdio` for the journal, the socket and threads; `rpath wpath cpath` for
/// the request and signature files under the state directory and for
/// hashing workers; `flock` because the task named it (the journal lock is
/// taken before this, so it can probably go); `unix` for accept(2); `proc
/// exec` to start `ssh-keygen` and the workers.
pub const PLEDGE_PROMISES: &str = "stdio rpath wpath cpath flock unix proc exec";

/// What a started program is restricted to: nothing is set. With `None`,
/// execve(2) on OpenBSD starts the child with no pledge and with an empty
/// unveil list, so `ssh-keygen` and every worker run unconfined unless they
/// confine themselves. See the README for why this is not simply tightened.
pub const PLEDGE_EXECPROMISES: Option<&str> = None;

/// The name of the socket inside the state directory.
pub const SOCKET_NAME: &str = "broker.sock";

/// Binds the socket in the state directory, mode 0600. The directory is
/// already mode 0700 (the broker refuses any other), so nobody else can
/// reach the socket in the moment between bind(2) and chmod(2). A socket
/// file left by an earlier broker is removed: the journal lock, which the
/// caller holds, says that broker is gone.
pub fn bind(state_dir: &Path) -> io::Result<UnixListener> {
    let path = state_dir.join(SOCKET_NAME);
    match fs::remove_file(&path) {
        Ok(()) => {}
        Err(e) if e.kind() == io::ErrorKind::NotFound => {}
        Err(e) => return Err(e),
    }
    let listener = UnixListener::bind(&path)?;
    fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
    Ok(listener)
}

/// Confines the process: unveil, lock the list, pledge. Call it after the
/// broker is open and the socket is bound. On any system but OpenBSD this
/// does nothing and returns `Confined::No`.
pub fn confine(broker: &Broker) -> io::Result<Confined> {
    let text = |path: &Path| -> io::Result<String> {
        path.to_str().map(str::to_string).ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "path is not UTF-8"))
    };
    sandbox::unveil(&text(broker.state_dir())?, "rwc")?;
    sandbox::unveil(&text(broker.signers())?, "r")?;
    sandbox::unveil(&text(broker.workers_file())?, "r")?;
    sandbox::unveil(crate::broker::SSH_KEYGEN, "x")?;
    for worker in broker.workers().values() {
        sandbox::unveil(&text(&worker.path)?, "rx")?;
    }
    // The shipped workers are sh scripts.
    sandbox::unveil("/bin/sh", "x")?;
    // The standard library opens /dev/null for a child's standard input.
    sandbox::unveil("/dev/null", "rw")?;
    sandbox::unveil_lock()?;
    sandbox::pledge(PLEDGE_PROMISES, PLEDGE_EXECPROMISES)
}

fn refused(refusal: &Refusal) -> String {
    format!("refused {} {}\n", refusal.code.as_str(), refusal.message.replace('\n', " "))
}

fn malformed(why: &str) -> String {
    refused(&Refusal::new(Code::Malformed, why))
}

/// Worker output as reply lines. Every byte that is not printable ASCII
/// becomes `?`, so a worker cannot put a line of its own into the reply.
fn output_lines(prefix: &str, bytes: &[u8], out: &mut String) {
    if bytes.is_empty() {
        return;
    }
    let body = bytes.strip_suffix(b"\n").unwrap_or(bytes);
    for line in body.split(|&b| b == b'\n') {
        out.push_str(prefix);
        for &b in line {
            out.push(if b == b' ' || b.is_ascii_graphic() { b as char } else { '?' });
        }
        out.push('\n');
    }
}

/// Handles one request line, newline included, and returns the reply.
pub fn handle_line(broker: &mut Broker, raw: &[u8]) -> String {
    if raw.len() > MAX_LINE {
        return malformed("line too long");
    }
    let Some(body) = raw.strip_suffix(b"\n") else {
        return malformed("the line does not end with a newline");
    };
    if !body.iter().all(|&b| b == b' ' || b.is_ascii_graphic()) {
        return malformed("only printable ASCII is accepted");
    }
    // The check above makes this text.
    let Ok(line) = std::str::from_utf8(body) else {
        return malformed("only printable ASCII is accepted");
    };
    let words: Vec<&str> = line.split(' ').collect();
    if words.iter().any(|w| w.is_empty()) {
        return malformed("words are separated by exactly one space");
    }
    let count = |word: &str| -> Option<u32> { ops::canonical_number(word).and_then(|n| u32::try_from(n).ok()) };
    match words.as_slice() {
        ["request", cell, operation, attempts, ttl, args @ ..] => {
            let (Some(attempts), Some(ttl)) = (count(attempts), ops::canonical_number(ttl)) else {
                return malformed("COUNT and TTL-SECONDS are whole numbers");
            };
            match broker.request(cell, operation, attempts, ttl, args) {
                Ok(made) => format!(
                    "ok id={} requested={} expires={} file={}\n{}",
                    made.id,
                    made.request.requested,
                    made.request.expires,
                    made.file.display(),
                    made.request.canonical()
                ),
                Err(refusal) => refused(&refusal),
            }
        }
        ["approve", id, approved, signature] => {
            let Some(approved) = count(approved) else {
                return malformed("APPROVED-COUNT is a whole number");
            };
            match broker.approve(id, approved, signature) {
                Ok(done) => format!("ok id={} approved={} left={} key={}\n", done.id, done.approved, done.approved, done.key),
                Err(refusal) => refused(&refusal),
            }
        }
        ["dispatch", id] => match broker.dispatch(id) {
            Ok(done) => {
                let mut reply = format!("ok id={} status={} left={}", done.id, done.status, done.left);
                if done.truncated {
                    reply.push_str(" output=truncated");
                }
                if !done.result_recorded {
                    reply.push_str(" result=not-recorded");
                }
                reply.push('\n');
                output_lines("out: ", &done.stdout, &mut reply);
                output_lines("err: ", &done.stderr, &mut reply);
                reply
            }
            Err(refusal) => refused(&refusal),
        },
        ["revoke", id] => match broker.revoke(id) {
            Ok(()) => format!("ok id={id} state=revoked\n"),
            Err(refusal) => refused(&refusal),
        },
        ["status", id] => match broker.status(id) {
            Ok(report) => format!(
                "ok id={} state={} cell={} operation={} requested={} approved={} left={} expires={} boot-epoch={} unfinished={} last={}\n",
                report.id,
                report.state,
                report.request.cell,
                report.request.operation,
                report.request.requested,
                report.approved,
                report.left,
                report.request.expires,
                report.request.epoch,
                if report.unfinished { "yes" } else { "no" },
                report.last_status.as_deref().unwrap_or("-")
            ),
            Err(refusal) => refused(&refusal),
        },
        _ => malformed("unknown command or wrong number of words"),
    }
}

/// Reads one line from a client: at most `MAX_LINE` bytes, all of it within
/// `IO_TIMEOUT`, and nothing after the newline.
fn read_line(stream: &mut UnixStream) -> Result<Vec<u8>, &'static str> {
    let deadline = Instant::now() + IO_TIMEOUT;
    let mut line = Vec::new();
    let mut buffer = [0u8; 1024];
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err("the line took too long");
        }
        if stream.set_read_timeout(Some(left)).is_err() {
            return Err("cannot set a time limit on the connection");
        }
        let n = match stream.read(&mut buffer) {
            Ok(0) => return Err("the line does not end with a newline"),
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(_) => return Err("the line took too long"),
        };
        line.extend_from_slice(&buffer[..n]);
        if line.len() > MAX_LINE {
            return Err("line too long");
        }
        if let Some(end) = line.iter().position(|&b| b == b'\n') {
            if end + 1 != line.len() {
                return Err("one line for each connection");
            }
            return Ok(line);
        }
    }
}

fn handle_connection(broker: &mut Broker, mut stream: UnixStream) {
    let reply = match read_line(&mut stream) {
        Ok(line) => handle_line(broker, &line),
        Err(why) => malformed(why),
    };
    // A client that left does not undo anything: what was done is in the
    // journal.
    let _ = stream.set_write_timeout(Some(IO_TIMEOUT));
    let _ = stream.write_all(reply.as_bytes());
}

/// Serves connections one at a time until `stop` is set; the flag is looked
/// at after each connection.
pub fn serve(broker: &mut Broker, listener: &UnixListener, stop: &AtomicBool) -> io::Result<()> {
    while !stop.load(Ordering::SeqCst) {
        match listener.accept() {
            Ok((stream, _)) => handle_connection(broker, stream),
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            Err(e) => {
                eprintln!("pukara-broker: accept: {e}");
                std::thread::sleep(Duration::from_millis(100));
            }
        }
    }
    Ok(())
}

/// The path of the socket of the broker whose state is in `state_dir`.
pub fn socket_path(state_dir: &Path) -> PathBuf {
    state_dir.join(SOCKET_NAME)
}

/// Sends one line to the broker and returns the whole reply. The reply can
/// take as long as a worker's time limit, so there is no limit here.
pub fn client(state_dir: &Path, line: &str) -> io::Result<String> {
    let mut stream = UnixStream::connect(socket_path(state_dir))?;
    stream.write_all(line.as_bytes())?;
    stream.write_all(b"\n")?;
    let mut reply = String::new();
    stream.read_to_string(&mut reply)?;
    Ok(reply)
}
