// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The two texts of the protocol: the canonical request, which the broker
//! writes when a request arrives, and the approval text, which a person
//! signs. Both are `key: value` lines in a fixed order, each ended by a
//! newline, and there is exactly one way to write each.
//!
//! The approval text is a function of the request and the approved count and
//! of nothing else, so the tool that prints it for the person and the broker
//! that checks the signature compute the same bytes (second audit, finding
//! 18, option 1: what is signed is defined by the protocol).

use crate::ops;
use pukara_common::{hex, sha256};

/// First line of a canonical request.
pub const REQUEST_FORMAT: &str = "pukara-request-v1";

/// First line of an approval text.
pub const APPROVAL_FORMAT: &str = "pukara-approval-v1";

/// The only binding mode the prototype has (decision BI, option 1).
pub const BINDING: &str = "content";

/// Most attempts one request may ask for.
pub const MAX_COUNT: u32 = 1000;

/// One request, as the broker recorded it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Request {
    /// The broker instance: 32 hexadecimal digits, made at the first start.
    pub instance: String,
    /// The boot epoch the request was made in.
    pub epoch: u64,
    /// The sequence number of the journal record that holds the request.
    pub sequence: u64,
    /// A fresh value the broker chose: 32 hexadecimal digits.
    pub nonce: String,
    pub cell: String,
    pub operation: String,
    pub args: Vec<String>,
    /// The attempts asked for, 1 to `MAX_COUNT`.
    pub requested: u32,
    /// Absolute Unix time after which nothing is dispatched.
    pub expires: u64,
    /// SHA-256 of the worker, as the workers table gave it at the request.
    pub worker_sha256: String,
    /// The directory the workers table hands to the worker, if any.
    pub worker_dir: Option<String>,
}

fn hex_ok(text: &str, digits: usize) -> bool {
    text.len() == digits && text.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// Whether `text` may be the directory handed to a worker: absolute, plain
/// characters, no `..`, no doubled or trailing slash.
pub fn worker_dir_ok(text: &str) -> bool {
    text.len() > 1
        && text.len() <= 255
        && text.starts_with('/')
        && !text.ends_with('/')
        && !text.contains("//")
        && !text.contains("..")
        && text.bytes().all(|b| b.is_ascii_alphanumeric() || b"._/+-".contains(&b))
}

/// Whether `text` has the shape of a request id: `r`, the sequence number,
/// `-`, sixteen hexadecimal digits. Checked before an id goes into a path.
pub fn id_ok(text: &str) -> bool {
    let Some(rest) = text.strip_prefix('r') else { return false };
    let Some((sequence, tail)) = rest.split_once('-') else { return false };
    ops::canonical_number(sequence).is_some_and(|n| n > 0) && hex_ok(tail, 16)
}

impl Request {
    /// The canonical request: what `DIR/requests/ID.request` holds.
    pub fn canonical(&self) -> String {
        let mut out = String::new();
        out.push_str(&format!("format: {REQUEST_FORMAT}\n"));
        out.push_str(&format!("broker: {}\n", self.instance));
        out.push_str(&format!("boot-epoch: {}\n", self.epoch));
        out.push_str(&format!("sequence: {}\n", self.sequence));
        out.push_str(&format!("nonce: {}\n", self.nonce));
        self.push_tail(&mut out, None);
        out
    }

    /// SHA-256 of the canonical request.
    pub fn digest(&self) -> [u8; 32] {
        sha256::digest(self.canonical().as_bytes())
    }

    /// The request id: unique for good within one journal because of the
    /// sequence number, and not guessable because the digest covers the
    /// nonce.
    pub fn id(&self) -> String {
        format!("r{}-{}", self.sequence, &hex(&self.digest())[..16])
    }

    /// The exact bytes a person signs to approve `approved` attempts.
    pub fn approval_text(&self, approved: u32) -> String {
        let mut out = String::new();
        out.push_str(&format!("format: {APPROVAL_FORMAT}\n"));
        out.push_str(&format!("broker: {}\n", self.instance));
        out.push_str(&format!("boot-epoch: {}\n", self.epoch));
        out.push_str(&format!("request-id: {}\n", self.id()));
        out.push_str(&format!("request-sha256: {}\n", hex(&self.digest())));
        out.push_str(&format!("nonce: {}\n", self.nonce));
        self.push_tail(&mut out, Some(approved));
        out
    }

    fn push_tail(&self, out: &mut String, approved: Option<u32>) {
        out.push_str(&format!("cell: {}\n", self.cell));
        out.push_str(&format!("operation: {}\n", self.operation));
        for arg in &self.args {
            out.push_str(&format!("arg: {arg}\n"));
        }
        out.push_str(&format!("requested-count: {}\n", self.requested));
        if let Some(approved) = approved {
            out.push_str(&format!("approved-count: {approved}\n"));
        }
        out.push_str(&format!("expires: {}\n", self.expires));
        out.push_str(&format!("binding: {BINDING}\n"));
        out.push_str(&format!("worker-sha256: {}\n", self.worker_sha256));
        out.push_str(&format!("worker-dir: {}\n", self.worker_dir.as_deref().unwrap_or("-")));
    }

    /// Checks every field against its grammar. A request that fails this is
    /// never written, signed or dispatched.
    pub fn check(&self) -> Result<(), String> {
        if !hex_ok(&self.instance, 32) {
            return Err("broker instance is not 32 hexadecimal digits".into());
        }
        if self.epoch == 0 || self.sequence == 0 {
            return Err("boot epoch and sequence start at 1".into());
        }
        if !hex_ok(&self.nonce, 32) {
            return Err("nonce is not 32 hexadecimal digits".into());
        }
        if !ops::cell_ok(&self.cell) {
            return Err("cell name not allowed".into());
        }
        if let Err(e) = ops::validate(&self.operation, &self.args) {
            return Err(format!("operation or arguments not allowed: {e:?}"));
        }
        if self.requested == 0 || self.requested > MAX_COUNT {
            return Err("requested count out of range".into());
        }
        if !hex_ok(&self.worker_sha256, 64) {
            return Err("worker hash is not 64 hexadecimal digits".into());
        }
        if let Some(dir) = &self.worker_dir {
            if !worker_dir_ok(dir) {
                return Err("worker directory not allowed".into());
            }
        }
        Ok(())
    }

    /// Reads a canonical request back. Strict: the text must be exactly what
    /// `canonical` writes for the request it describes.
    pub fn parse(text: &str) -> Result<Request, String> {
        let mut lines = Lines { lines: text.split('\n').collect(), at: 0 };
        let number = |key: &str, value: &str| -> Result<u64, String> {
            ops::canonical_number(value).ok_or_else(|| format!("{key} is not a canonical number"))
        };
        if lines.take("format")? != REQUEST_FORMAT {
            return Err("not a canonical request of this version".into());
        }
        let instance = lines.take("broker")?.to_string();
        let epoch = number("boot-epoch", lines.take("boot-epoch")?)?;
        let sequence = number("sequence", lines.take("sequence")?)?;
        let nonce = lines.take("nonce")?.to_string();
        let cell = lines.take("cell")?.to_string();
        let operation = lines.take("operation")?.to_string();
        let mut args = Vec::new();
        while let Some(value) = lines.take_if("arg") {
            if args.len() == ops::MAX_ARGS {
                return Err("too many arguments".into());
            }
            args.push(value.to_string());
        }
        let requested = number("requested-count", lines.take("requested-count")?)?;
        let expires = number("expires", lines.take("expires")?)?;
        if lines.take("binding")? != BINDING {
            return Err("binding mode not supported".into());
        }
        let worker_sha256 = lines.take("worker-sha256")?.to_string();
        let worker_dir = match lines.take("worker-dir")? {
            "-" => None,
            dir => Some(dir.to_string()),
        };
        let request = Request {
            instance,
            epoch,
            sequence,
            nonce,
            cell,
            operation,
            args,
            requested: u32::try_from(requested).map_err(|_| "requested count out of range".to_string())?,
            expires,
            worker_sha256,
            worker_dir,
        };
        request.check()?;
        // One way to write it: anything else (a stray line, a missing final
        // newline, a carriage return) is not this request.
        if request.canonical() != text {
            return Err("the text is not in canonical form".into());
        }
        Ok(request)
    }
}

/// The lines of a text, read in order.
struct Lines<'a> {
    lines: Vec<&'a str>,
    at: usize,
}

impl<'a> Lines<'a> {
    /// The value of the next line if its key is `key`; the line is then used.
    fn take_if(&mut self, key: &str) -> Option<&'a str> {
        let line = self.lines.get(self.at)?;
        let value = line.strip_prefix(key)?.strip_prefix(": ")?;
        self.at += 1;
        Some(value)
    }

    fn take(&mut self, key: &str) -> Result<&'a str, String> {
        self.take_if(key).ok_or_else(|| format!("expected a line \"{key}: ...\""))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    pub fn sample() -> Request {
        Request {
            instance: "00112233445566778899aabbccddeeff".into(),
            epoch: 3,
            sequence: 12,
            nonce: "ffeeddccbbaa99887766554433221100".into(),
            cell: "web1".into(),
            operation: "egress-allow".into(),
            args: vec!["example.org".into(), "443".into()],
            requested: 5,
            expires: 1_800_000_000,
            worker_sha256: "ab".repeat(32),
            worker_dir: Some("/var/pukara/egress".into()),
        }
    }

    #[test]
    fn canonical_request_is_fixed() {
        let expected = "format: pukara-request-v1\n\
                        broker: 00112233445566778899aabbccddeeff\n\
                        boot-epoch: 3\n\
                        sequence: 12\n\
                        nonce: ffeeddccbbaa99887766554433221100\n\
                        cell: web1\n\
                        operation: egress-allow\n\
                        arg: example.org\n\
                        arg: 443\n\
                        requested-count: 5\n\
                        expires: 1800000000\n\
                        binding: content\n\
                        worker-sha256: abababababababababababababababababababababababababababababababab\n\
                        worker-dir: /var/pukara/egress\n";
        assert_eq!(sample().canonical(), expected);
    }

    #[test]
    fn approval_text_is_fixed_and_carries_the_count() {
        let request = sample();
        let text = request.approval_text(2);
        let id = request.id();
        let digest = hex(&request.digest());
        let expected = format!(
            "format: pukara-approval-v1\n\
             broker: 00112233445566778899aabbccddeeff\n\
             boot-epoch: 3\n\
             request-id: {id}\n\
             request-sha256: {digest}\n\
             nonce: ffeeddccbbaa99887766554433221100\n\
             cell: web1\n\
             operation: egress-allow\n\
             arg: example.org\n\
             arg: 443\n\
             requested-count: 5\n\
             approved-count: 2\n\
             expires: 1800000000\n\
             binding: content\n\
             worker-sha256: {}\n\
             worker-dir: /var/pukara/egress\n",
            "ab".repeat(32)
        );
        assert_eq!(text, expected);
        assert_ne!(request.approval_text(2), request.approval_text(3));
        assert!(id_ok(&id));
        assert!(id.starts_with("r12-"));
    }

    #[test]
    fn every_bound_field_changes_the_approval_text() {
        let base = sample();
        let text = base.approval_text(2);
        let mut changed: Vec<Request> = Vec::new();
        let mut edit = |f: &dyn Fn(&mut Request)| {
            let mut copy = base.clone();
            f(&mut copy);
            changed.push(copy);
        };
        edit(&|r| r.instance = "10112233445566778899aabbccddeeff".into());
        edit(&|r| r.epoch = 4);
        edit(&|r| r.sequence = 13);
        edit(&|r| r.nonce = "0feeddccbbaa99887766554433221100".into());
        edit(&|r| r.cell = "web2".into());
        edit(&|r| r.operation = "egress-deny".into());
        edit(&|r| r.args[0] = "example.net".into());
        edit(&|r| r.args[1] = "80".into());
        edit(&|r| r.requested = 6);
        edit(&|r| r.expires += 1);
        edit(&|r| r.worker_sha256 = "ac".repeat(32));
        edit(&|r| r.worker_dir = None);
        assert_eq!(changed.len(), 12);
        for other in changed {
            assert!(other.check().is_ok());
            assert_ne!(other.approval_text(2), text, "{other:?}");
            assert_ne!(other.id(), base.id(), "{other:?}");
        }
    }

    #[test]
    fn parse_is_the_inverse_of_canonical() {
        let request = sample();
        assert_eq!(Request::parse(&request.canonical()), Ok(request.clone()));
        let mut bare = request.clone();
        bare.operation = "cell-destroy".into();
        bare.args.clear();
        bare.worker_dir = None;
        assert_eq!(Request::parse(&bare.canonical()), Ok(bare));
    }

    #[test]
    fn parse_refuses_anything_not_canonical() {
        let good = sample().canonical();
        assert!(Request::parse(&good).is_ok());
        let cases = [
            good.trim_end().to_string(),
            format!("{good}\n"),
            format!("{good}extra: 1\n"),
            good.replace('\n', "\r\n"),
            good.replace("requested-count: 5", "requested-count: 05"),
            good.replace("requested-count: 5", "requested-count: 1001"),
            good.replace("requested-count: 5", "requested-count: 0"),
            good.replace("cell: web1", "cell: ../web1"),
            good.replace("arg: 443", "arg: 443\narg: 80"),
            good.replace("arg: example.org", "arg: example.org\narg: $(id)"),
            good.replace("operation: egress-allow", "operation: run"),
            good.replace("binding: content", "binding: path"),
            good.replace("worker-dir: /var/pukara/egress", "worker-dir: /var/../etc"),
            good.replace("format: pukara-request-v1", "format: pukara-request-v2"),
            good.replace("boot-epoch: 3\n", ""),
            good.replace("nonce: ff", "nonce: FF"),
            String::new(),
        ];
        for bad in cases {
            assert!(Request::parse(&bad).is_err(), "accepted: {bad:?}");
        }
    }

    #[test]
    fn id_shape() {
        for good in ["r1-0123456789abcdef", "r18446744073709551615-ffffffffffffffff"] {
            assert!(id_ok(good), "{good:?}");
        }
        for bad in [
            "",
            "r",
            "r1",
            "r0-0123456789abcdef",
            "r01-0123456789abcdef",
            "1-0123456789abcdef",
            "r1-0123456789abcde",
            "r1-0123456789ABCDEF",
            "r1-0123456789abcdef0",
            "r1-../../../etc/pas",
            "r-1-0123456789abcdef",
            "r1-0123456789abcdef\n",
        ] {
            assert!(!id_ok(bad), "{bad:?}");
        }
    }
}
