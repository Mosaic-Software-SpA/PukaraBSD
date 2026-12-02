// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Reading and parsing the one request the proxy understands:
//! `CONNECT host:port HTTP/1.1`.
//!
//! Only the request line is looked at. Header lines are read, because they
//! are part of the head, and then dropped: they are never matched and never
//! logged.

use crate::allow::{parse_dest, Dest};
use std::io::{self, Read};
use std::net::TcpStream;
use std::time::{Duration, Instant};

/// Why no request head could be read.
#[derive(Debug, PartialEq, Eq)]
pub enum HeadError {
    /// The peer closed without sending anything.
    Empty,
    /// The peer stopped sending before the head was complete.
    Incomplete,
    /// The head did not end within the time allowed.
    Timeout,
    /// The head is longer than the cap.
    TooLarge,
    /// A byte that cannot be part of an HTTP head (a TLS hello, for one).
    BadByte,
    Io(io::ErrorKind),
}

/// A request head as it came in.
#[derive(Debug)]
pub struct Head {
    /// Everything before the empty line.
    pub text: String,
    /// Bytes that arrived behind the head. They belong to the tunnel.
    pub rest: Vec<u8>,
}

fn head_byte_ok(b: u8) -> bool {
    (0x20..=0x7e).contains(&b) || b == b'\r' || b == b'\n' || b == b'\t'
}

/// Reads up to the first empty line. At most `max` bytes of head are
/// accepted and the whole head has to arrive within `timeout`, however
/// slowly the bytes come.
pub fn read_head(stream: &mut TcpStream, max: usize, timeout: Duration) -> Result<Head, HeadError> {
    let deadline = Instant::now() + timeout;
    let mut buffer: Vec<u8> = Vec::with_capacity(1024);
    let mut piece = [0u8; 1024];
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err(HeadError::Timeout);
        }
        stream.set_read_timeout(Some(left)).map_err(|e| HeadError::Io(e.kind()))?;
        let want = piece.len().min(max + 1 - buffer.len());
        let got = match stream.read(&mut piece[..want]) {
            Ok(0) if buffer.is_empty() => return Err(HeadError::Empty),
            Ok(0) => return Err(HeadError::Incomplete),
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) if matches!(e.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut) => {
                return Err(HeadError::Timeout)
            }
            Err(e) => return Err(HeadError::Io(e.kind())),
        };
        let searched_from = buffer.len().saturating_sub(3);
        buffer.extend_from_slice(&piece[..got]);
        let end = buffer[searched_from..].windows(4).position(|w| w == b"\r\n\r\n").map(|p| p + searched_from);
        let head_part = &buffer[..end.unwrap_or(buffer.len())];
        if !head_part.iter().copied().all(head_byte_ok) {
            return Err(HeadError::BadByte);
        }
        match end {
            Some(end) if end + 4 <= max => {
                // The bytes were checked above: all ASCII.
                let text = String::from_utf8_lossy(&buffer[..end]).into_owned();
                return Ok(Head { text, rest: buffer[end + 4..].to_vec() });
            }
            Some(_) => return Err(HeadError::TooLarge),
            None if buffer.len() > max => return Err(HeadError::TooLarge),
            None => {}
        }
    }
}

/// Why a request line is refused, with the status that answers it.
#[derive(Debug, PartialEq, Eq)]
pub enum RequestError {
    /// 400.
    BadSyntax(&'static str),
    /// 405. The method is a short run of upper-case letters, safe to log.
    MethodNotAllowed(String),
}

/// Parses the head of a request and returns the destination asked for.
pub fn parse_request(head: &str) -> Result<Dest, RequestError> {
    let line = head.split("\r\n").next().unwrap_or("");
    if line.contains('\r') || line.contains('\n') || line.contains('\t') {
        return Err(RequestError::BadSyntax("stray control character in the request line"));
    }
    let parts: Vec<&str> = line.split(' ').collect();
    if parts.len() != 3 || parts.iter().any(|p| p.is_empty()) {
        return Err(RequestError::BadSyntax("request line is not 'METHOD target HTTP/1.x'"));
    }
    let (method, target, version) = (parts[0], parts[1], parts[2]);
    if method.len() > 16 || !method.bytes().all(|b| b.is_ascii_uppercase()) {
        return Err(RequestError::BadSyntax("method is not a short upper-case word"));
    }
    if version != "HTTP/1.1" && version != "HTTP/1.0" {
        return Err(RequestError::BadSyntax("version is not HTTP/1.1 or HTTP/1.0"));
    }
    if method != "CONNECT" {
        return Err(RequestError::MethodNotAllowed(method.to_string()));
    }
    parse_dest(&target.to_ascii_lowercase()).map_err(RequestError::BadSyntax)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::allow::Host;

    #[test]
    fn connect_lines() {
        let dest = parse_request("CONNECT API.Example.com:443 HTTP/1.1\r\nHost: ignored:1\r\nX: y").unwrap();
        assert_eq!(dest.host, Host::Name("api.example.com".to_string()));
        assert_eq!(dest.port, 443);
        assert!(parse_request("CONNECT example.com:443 HTTP/1.0").is_ok());
        assert!(matches!(parse_request("CONNECT 192.0.2.1:80 HTTP/1.1").unwrap().host, Host::Ip(_)));
        assert!(matches!(parse_request("CONNECT [2001:DB8::1]:80 HTTP/1.1").unwrap().host, Host::Ip(_)));
    }

    #[test]
    fn other_methods_are_405() {
        for line in
            ["GET / HTTP/1.1", "GET http://example.com/ HTTP/1.1", "POST example.com:443 HTTP/1.1", "OPTIONS * HTTP/1.1"]
        {
            assert!(matches!(parse_request(line), Err(RequestError::MethodNotAllowed(_))), "{line}");
        }
    }

    #[test]
    fn bad_syntax_is_400() {
        for line in [
            "",
            "CONNECT",
            "CONNECT example.com:443",
            "CONNECT  example.com:443 HTTP/1.1",
            "CONNECT example.com:443 HTTP/1.1 ",
            " CONNECT example.com:443 HTTP/1.1",
            "CONNECT example.com:443 HTTP/2",
            "CONNECT example.com:443 http/1.1",
            "connect example.com:443 HTTP/1.1",
            "CONNECT example.com HTTP/1.1",
            "CONNECT example.com:0 HTTP/1.1",
            "CONNECT http://example.com:443/ HTTP/1.1",
            "CONNECT example.com:443/ HTTP/1.1",
            "CONNECT user@example.com:443 HTTP/1.1",
            "CONNECT 127.1:80 HTTP/1.1",
            "CONNECT 0x7f000001:80 HTTP/1.1",
            "CONNECT ::1:80 HTTP/1.1",
            "CONNECT\texample.com:443\tHTTP/1.1",
            "CONNECT example.com:443 HTTP/1.1\nHost: x",
            "hello world",
        ] {
            assert!(matches!(parse_request(line), Err(RequestError::BadSyntax(_))), "{line:?}");
        }
    }
}
