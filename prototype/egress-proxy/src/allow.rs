// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Destinations and the allow-list of one cell.
//!
//! The file `DIR/CELL.allow` holds one `host:port` per line. Lines that are
//! empty or start with `#` are skipped. Anything else that does not parse
//! makes the whole file invalid, and an invalid file allows nothing: a line
//! that was meant to narrow the list must never be dropped in silence.

use crate::limits::{MAX_ALLOW_ENTRIES, MAX_ALLOW_FILE_BYTES, MAX_CELL_NAME};
use std::collections::HashSet;
use std::fmt;
use std::fs::File;
use std::io::{self, Read};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
use std::path::Path;

/// The host part of a destination.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum Host {
    /// A DNS name, lower case, checked by `parse_name`.
    Name(String),
    /// An address written out. It is allowed only when the list holds this
    /// very address.
    Ip(IpAddr),
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct Dest {
    pub host: Host,
    pub port: u16,
}

impl fmt::Display for Dest {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match &self.host {
            Host::Name(name) => write!(f, "{}:{}", name, self.port),
            Host::Ip(IpAddr::V4(ip)) => write!(f, "{}:{}", ip, self.port),
            Host::Ip(IpAddr::V6(ip)) => write!(f, "[{}]:{}", ip, self.port),
        }
    }
}

/// A DNS name by a strict grammar: at most 253 bytes; labels of 1 to 63
/// bytes from `a-z`, `0-9` and `-`, separated by single dots; no label starts
/// or ends with `-`; no trailing dot; no upper case.
///
/// The last label must not be a number, in decimal or as `0x...`. Such a
/// name is not a name: the system resolver reads `127.1`, `2130706433` and
/// `0x7f000001` as addresses.
fn parse_name(text: &str) -> Result<String, &'static str> {
    if text.is_empty() || text.len() > 253 {
        return Err("host name is empty or too long");
    }
    let mut last = "";
    for label in text.split('.') {
        if label.is_empty() || label.len() > 63 {
            return Err("host name has an empty or too long label");
        }
        if !label.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-') {
            return Err("host name has a character outside a-z, 0-9, '-' and '.'");
        }
        if label.starts_with('-') || label.ends_with('-') {
            return Err("host name label starts or ends with '-'");
        }
        last = label;
    }
    let numeric = last.bytes().all(|b| b.is_ascii_digit())
        || (last.starts_with("0x") && last[2..].bytes().all(|b| b.is_ascii_hexdigit()));
    if numeric {
        return Err("host name ends in a number, so it would be read as an address");
    }
    Ok(text.to_string())
}

fn parse_host(text: &str) -> Result<Host, &'static str> {
    if let Some(inner) = text.strip_prefix('[') {
        let inner = inner.strip_suffix(']').ok_or("'[' without ']'")?;
        let ip: Ipv6Addr = inner.parse().map_err(|_| "not an IPv6 address")?;
        if ip.to_string() != inner {
            return Err("IPv6 address is not in its canonical form");
        }
        return Ok(Host::Ip(IpAddr::V6(ip)));
    }
    if text.contains(':') {
        return Err("an IPv6 address must be in brackets");
    }
    if let Ok(ip) = text.parse::<Ipv4Addr>() {
        if ip.to_string() != text {
            return Err("IPv4 address is not in its canonical form");
        }
        return Ok(Host::Ip(IpAddr::V4(ip)));
    }
    parse_name(text).map(Host::Name)
}

fn parse_port(text: &str) -> Result<u16, &'static str> {
    if text.is_empty() || text.len() > 5 || !text.bytes().all(|b| b.is_ascii_digit()) || text.starts_with('0') {
        return Err("port is not a number from 1 to 65535");
    }
    text.parse::<u16>().map_err(|_| "port is not a number from 1 to 65535")
}

/// Parses `host:port`. Strict: the caller lower-cases a request first; in an
/// allow-list an upper-case letter is an error.
pub fn parse_dest(text: &str) -> Result<Dest, &'static str> {
    let (host, port) = text.rsplit_once(':').ok_or("no ':port'")?;
    Ok(Dest { host: parse_host(host)?, port: parse_port(port)? })
}

/// A cell name is part of a file name, so it is kept to a small alphabet.
pub fn cell_name_ok(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= MAX_CELL_NAME
        && name.as_bytes()[0].is_ascii_alphanumeric()
        && name.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_')
}

/// Why an allow-list allows nothing.
#[derive(Debug)]
pub enum AllowError {
    Missing,
    Unreadable(io::ErrorKind),
    NotAFile,
    TooLarge,
    Malformed { line: usize, reason: &'static str },
}

impl AllowError {
    /// A fixed word for the `reason` field of the log.
    pub fn reason(&self) -> &'static str {
        match self {
            AllowError::Missing => "allow-list-missing",
            AllowError::Unreadable(_) => "allow-list-unreadable",
            AllowError::NotAFile => "allow-list-not-a-file",
            AllowError::TooLarge => "allow-list-too-large",
            AllowError::Malformed { .. } => "allow-list-malformed",
        }
    }
}

impl fmt::Display for AllowError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            AllowError::Missing => write!(f, "the allow-list does not exist"),
            AllowError::Unreadable(kind) => write!(f, "the allow-list cannot be read: {kind:?}"),
            AllowError::NotAFile => write!(f, "the allow-list is not a regular file"),
            AllowError::TooLarge => write!(f, "the allow-list is larger than {MAX_ALLOW_FILE_BYTES} bytes"),
            AllowError::Malformed { line, reason } => write!(f, "line {line}: {reason}"),
        }
    }
}

#[derive(Debug, Default)]
pub struct AllowList {
    entries: HashSet<Dest>,
}

impl AllowList {
    pub fn contains(&self, dest: &Dest) -> bool {
        self.entries.contains(dest)
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
}

/// Parses the text of an allow-list. One bad line fails the whole text.
pub fn parse_allow(raw: &[u8]) -> Result<AllowList, AllowError> {
    let malformed = |line, reason| AllowError::Malformed { line, reason };
    let text = std::str::from_utf8(raw).map_err(|_| malformed(0, "not UTF-8"))?;
    let mut entries = HashSet::new();
    for (index, line) in text.split('\n').enumerate() {
        let number = index + 1;
        if line.bytes().any(|b| b.is_ascii_control() && b != b'\t') {
            return Err(malformed(number, "control character (a carriage return?)"));
        }
        let line = line.trim_matches(|c| c == ' ' || c == '\t');
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let dest = parse_dest(line).map_err(|reason| malformed(number, reason))?;
        entries.insert(dest);
        if entries.len() > MAX_ALLOW_ENTRIES {
            return Err(malformed(number, "too many entries"));
        }
    }
    Ok(AllowList { entries })
}

/// Reads `dir/cell.allow` afresh. Any error means "deny everything".
pub fn load(dir: &Path, cell: &str) -> Result<AllowList, AllowError> {
    let path = dir.join(format!("{cell}.allow"));
    let file = File::open(&path).map_err(|e| match e.kind() {
        io::ErrorKind::NotFound => AllowError::Missing,
        kind => AllowError::Unreadable(kind),
    })?;
    let regular = file.metadata().map(|m| m.is_file()).map_err(|e| AllowError::Unreadable(e.kind()))?;
    if !regular {
        return Err(AllowError::NotAFile);
    }
    let mut raw = Vec::new();
    file.take(MAX_ALLOW_FILE_BYTES as u64 + 1).read_to_end(&mut raw).map_err(|e| AllowError::Unreadable(e.kind()))?;
    if raw.len() > MAX_ALLOW_FILE_BYTES {
        return Err(AllowError::TooLarge);
    }
    parse_allow(&raw)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn name(text: &str, port: u16) -> Dest {
        Dest { host: Host::Name(text.to_string()), port }
    }

    #[test]
    fn destinations() {
        assert_eq!(parse_dest("api.example.com:443"), Ok(name("api.example.com", 443)));
        assert_eq!(parse_dest("localhost:1"), Ok(name("localhost", 1)));
        assert_eq!(parse_dest("a-b.c9.xn--p1ai:65535"), Ok(name("a-b.c9.xn--p1ai", 65535)));
        assert_eq!(
            parse_dest("192.0.2.7:80"),
            Ok(Dest { host: Host::Ip("192.0.2.7".parse().unwrap()), port: 80 })
        );
        assert_eq!(
            parse_dest("[2001:db8::1]:443"),
            Ok(Dest { host: Host::Ip("2001:db8::1".parse().unwrap()), port: 443 })
        );
        for bad in [
            "",
            "example.com",
            ":443",
            "example.com:",
            "example.com:0",
            "example.com:65536",
            "example.com:080",
            "example.com:+80",
            "example.com:80 ",
            "Example.com:443",
            "*.example.com:443",
            "example..com:443",
            ".example.com:443",
            "example.com.:443",
            "-a.example.com:443",
            "a-.example.com:443",
            "exa_mple.com:443",
            "exa mple.com:443",
            "example.com/path:443",
            "user@example.com:443",
            "é.example.com:443",
            // Forms that a resolver would read as an address.
            "127.1:80",
            "2130706433:80",
            "0x7f000001:80",
            "0x7f.0.0.1:80",
            "017700000001:80",
            "127.0.0.1.:80",
            "127.000.0.1:80",
            "1.2.3.4.5:80",
            "example.123:80",
            // IPv6 must be bracketed and canonical.
            "::1:80",
            "[::1:80",
            "[::1]",
            "[0:0:0:0:0:0:0:1]:80",
            "[fe80::1%eth0]:80",
            "[127.0.0.1]:80",
        ] {
            assert!(parse_dest(bad).is_err(), "{bad:?} was accepted");
        }
        let long_label = format!("{}.com:443", "a".repeat(64));
        assert!(parse_dest(&long_label).is_err());
        let long_name = format!("{}:443", ["abcdefgh"; 32].join("."));
        assert!(long_name.len() > 253 && parse_dest(&long_name).is_err());
    }

    #[test]
    fn display_round_trips() {
        for text in ["api.example.com:443", "192.0.2.7:80", "[2001:db8::1]:443", "[::ffff:127.0.0.1]:1"] {
            assert_eq!(parse_dest(text).unwrap().to_string(), text);
        }
    }

    #[test]
    fn allow_list_text() {
        let text = b"# model API\napi.example.com:443\n\n  mirror.example.org:443\t\n192.0.2.7:80\n";
        let list = parse_allow(text).unwrap();
        assert_eq!(list.len(), 3);
        assert!(list.contains(&name("api.example.com", 443)));
        assert!(list.contains(&name("mirror.example.org", 443)));
        assert!(!list.contains(&name("api.example.com", 80)));
        assert!(!list.contains(&name("example.com", 443)));
        assert!(parse_allow(b"").unwrap().is_empty());
        assert!(parse_allow(b"# only a comment").unwrap().is_empty());
        // No newline at the end is fine.
        assert_eq!(parse_allow(b"a.example:1").unwrap().len(), 1);
    }

    #[test]
    fn one_bad_line_fails_the_whole_list() {
        for bad in [
            &b"api.example.com:443\n*.example.com:443\n"[..],
            b"api.example.com:443\nAPI.example.com:443\n",
            b"api.example.com:443\r\n",
            b"api.example.com:443 # inline comment\n",
            b"api.example.com:443\nexample.com\n",
            b"api.example.com:443\n\xff\n",
            b"api.example.com:443\n\0\n",
            b"api.example.com:443 mirror.example.org:443\n",
        ] {
            assert!(matches!(parse_allow(bad), Err(AllowError::Malformed { .. })), "{bad:?}");
        }
        match parse_allow(b"a.example:1\n\nbad line\n") {
            Err(AllowError::Malformed { line: 3, .. }) => {}
            other => panic!("{other:?}"),
        }
        let many: String = (0..=MAX_ALLOW_ENTRIES).map(|i| format!("h{i}.example:443\n")).collect();
        assert!(matches!(parse_allow(many.as_bytes()), Err(AllowError::Malformed { .. })));
    }

    #[test]
    fn cell_names() {
        for good in ["a", "agent-1", "cell_7", "0x"] {
            assert!(cell_name_ok(good), "{good}");
        }
        let long = "a".repeat(MAX_CELL_NAME + 1);
        for bad in ["", "..", "a/b", "A", "-a", "_a", "a.b", "a b", long.as_str()] {
            assert!(!cell_name_ok(bad), "{bad}");
        }
    }
}
