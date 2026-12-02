// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Helpers for the tests and for `smoke.sh`, so that neither needs `curl` or
//! `nc`: a client that sends one CONNECT, and an echo listener. Neither is
//! part of the proxy.

use crate::limits::MAX_HEAD_BYTES;
use crate::request::read_head;
use std::io::{self, Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

const PROBE_TIMEOUT: Duration = Duration::from_secs(10);
const ECHO_MAX_CLIENTS: usize = 32;
const ECHO_IDLE: Duration = Duration::from_secs(60);

/// What the proxy answered to one CONNECT.
#[derive(Debug)]
pub struct Probe {
    /// The first line of the answer.
    pub status_line: String,
    /// The number in it; 0 if there is none.
    pub status: u16,
    /// With `echo`: whether the text came back through the tunnel.
    pub echoed: Option<bool>,
}

/// Sends `CONNECT target HTTP/1.1` to `proxy`. With `echo`, and if the
/// answer is 200, writes the text into the tunnel and waits for the same
/// bytes to come back.
pub fn probe(proxy: SocketAddr, target: &str, echo: Option<&str>) -> io::Result<Probe> {
    let mut stream = TcpStream::connect_timeout(&proxy, PROBE_TIMEOUT)?;
    stream.set_write_timeout(Some(PROBE_TIMEOUT))?;
    stream.write_all(format!("CONNECT {target} HTTP/1.1\r\nHost: {target}\r\n\r\n").as_bytes())?;
    let head = read_head(&mut stream, MAX_HEAD_BYTES, PROBE_TIMEOUT)
        .map_err(|e| io::Error::other(format!("no answer from the proxy: {e:?}")))?;
    let status_line = head.text.split("\r\n").next().unwrap_or("").to_string();
    let status = status_line.split(' ').nth(1).and_then(|code| code.parse().ok()).unwrap_or(0);
    let mut echoed = None;
    if let (200, Some(text)) = (status, echo) {
        stream.write_all(text.as_bytes())?;
        let mut back = head.rest;
        stream.set_read_timeout(Some(PROBE_TIMEOUT))?;
        let mut piece = [0u8; 1024];
        while back.len() < text.len() {
            match stream.read(&mut piece) {
                Ok(0) | Err(_) => break,
                Ok(n) => back.extend_from_slice(&piece[..n]),
            }
        }
        echoed = Some(back == text.as_bytes());
    }
    Ok(Probe { status_line, status, echoed })
}

/// TEST HELPER. Sends every byte back to its sender. Returns only when
/// accepting fails.
pub fn echo_serve(listener: TcpListener) -> io::Result<()> {
    let clients = Arc::new(AtomicUsize::new(0));
    loop {
        let (stream, _) = listener.accept()?;
        if clients.load(Ordering::SeqCst) >= ECHO_MAX_CLIENTS {
            continue; // dropped: closed without an answer
        }
        clients.fetch_add(1, Ordering::SeqCst);
        let clients = clients.clone();
        let spawned = thread::Builder::new().spawn(move || {
            echo_one(stream);
            clients.fetch_sub(1, Ordering::SeqCst);
        });
        if spawned.is_err() {
            // The closure was dropped without running.
            return Err(io::Error::other("cannot start a thread"));
        }
    }
}

fn echo_one(mut stream: TcpStream) {
    let _ = stream.set_read_timeout(Some(ECHO_IDLE));
    let _ = stream.set_write_timeout(Some(ECHO_IDLE));
    let mut buffer = [0u8; 4096];
    loop {
        match stream.read(&mut buffer) {
            Ok(0) | Err(_) => return,
            Ok(n) => {
                if stream.write_all(&buffer[..n]).is_err() {
                    return;
                }
            }
        }
    }
}
