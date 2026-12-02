// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The closed list of typed operations (decision BF) and the grammar of
//! every argument. Nothing here runs anything; an operation that is not in
//! `OPERATIONS` does not exist, and there is no "run a command" entry.

/// Most arguments any operation takes; also the cap the protocol applies
/// before it knows the operation.
pub const MAX_ARGS: usize = 8;

/// Longest argument, in bytes: the longest DNS name.
pub const MAX_ARG_LEN: usize = 253;

/// Longest cell name, in bytes.
pub const MAX_CELL_LEN: usize = 31;

/// What one argument must look like.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ArgKind {
    /// A short lower-case name: a profile, a label.
    Name,
    /// A package name with an optional version, as in a signed package set.
    Package,
    /// A DNS host name, lower case, no trailing dot, never an address.
    DnsName,
    /// A TCP port, 1 to 65535, in canonical decimal.
    Port,
    /// 64 lower-case hexadecimal digits: an object named by its content.
    Sha256,
    /// A whole number in canonical decimal within the bounds, both included.
    Number { min: u64, max: u64 },
}

/// One typed operation: its name and what each argument is.
#[derive(Debug)]
pub struct Operation {
    pub name: &'static str,
    /// The label is for messages and for the README; the kind is the rule.
    pub args: &'static [(&'static str, ArgKind)],
}

/// The whole list. The target cell is not an argument: every operation
/// names exactly one cell, which the protocol carries separately.
pub const OPERATIONS: &[Operation] = &[
    Operation { name: "cell-create", args: &[("profile", ArgKind::Name)] },
    Operation { name: "cell-destroy", args: &[] },
    Operation {
        name: "cell-caps",
        args: &[
            ("memory-mb", ArgKind::Number { min: 16, max: 1_048_576 }),
            ("processes", ArgKind::Number { min: 1, max: 4096 }),
            ("cpu-percent", ArgKind::Number { min: 1, max: 100 }),
        ],
    },
    Operation { name: "egress-allow", args: &[("host", ArgKind::DnsName), ("port", ArgKind::Port)] },
    Operation { name: "egress-deny", args: &[("host", ArgKind::DnsName), ("port", ArgKind::Port)] },
    Operation { name: "tool-install", args: &[("package", ArgKind::Package)] },
    Operation { name: "tool-remove", args: &[("package", ArgKind::Package)] },
    Operation { name: "export-bundle", args: &[("bundle-sha256", ArgKind::Sha256)] },
    Operation { name: "snapshot-take", args: &[("label", ArgKind::Name)] },
    Operation { name: "snapshot-restore", args: &[("snapshot-sha256", ArgKind::Sha256)] },
];

/// The operation of that exact name, if it is on the list.
pub fn find(name: &str) -> Option<&'static Operation> {
    OPERATIONS.iter().find(|op| op.name == name)
}

/// Parses a whole number written the one canonical way: digits only, no
/// sign, no leading zero, no space.
pub fn canonical_number(text: &str) -> Option<u64> {
    if text.is_empty() || text.len() > 20 || !text.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    if text.len() > 1 && text.starts_with('0') {
        return None;
    }
    text.parse().ok()
}

/// A lower-case name: starts with a letter, then letters, digits and
/// hyphens, does not end with a hyphen. Used for cells, profiles and labels.
fn name_ok(text: &str, longest: usize) -> bool {
    let raw = text.as_bytes();
    !raw.is_empty()
        && raw.len() <= longest
        && raw[0].is_ascii_lowercase()
        && raw[raw.len() - 1] != b'-'
        && raw.iter().all(|&b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

/// Whether `text` may name a cell.
pub fn cell_ok(text: &str) -> bool {
    name_ok(text, MAX_CELL_LEN)
}

/// The rule every argument passes before its own grammar is looked at: a
/// short run of ASCII letters, digits and `. _ + -`, with no `..` and no
/// leading `-` (so that no worker can take it for an option).
pub fn token_ok(text: &str) -> bool {
    let raw = text.as_bytes();
    !raw.is_empty()
        && raw.len() <= MAX_ARG_LEN
        && raw[0] != b'-'
        && !text.contains("..")
        && raw.iter().all(|&b| b.is_ascii_alphanumeric() || b"._+-".contains(&b))
}

fn dns_name_ok(text: &str) -> bool {
    if text.is_empty() || text.len() > 253 {
        return false;
    }
    let mut last = "";
    for label in text.split('.') {
        let raw = label.as_bytes();
        if raw.is_empty() || raw.len() > 63 {
            return false;
        }
        if raw[0] == b'-' || raw[raw.len() - 1] == b'-' {
            return false;
        }
        if !raw.iter().all(|&b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-') {
            return false;
        }
        last = label;
    }
    // The last label starts with a letter, so nothing that any resolver
    // reads as an address ("10.0.0.1", "127.1", "0x7f000001") is a name.
    last.as_bytes()[0].is_ascii_lowercase()
}

fn package_ok(text: &str) -> bool {
    let raw = text.as_bytes();
    !raw.is_empty()
        && raw.len() <= 64
        && (raw[0].is_ascii_lowercase() || raw[0].is_ascii_digit())
        && raw.iter().all(|&b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"._+-".contains(&b))
}

fn sha256_ok(text: &str) -> bool {
    text.len() == 64 && text.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

impl ArgKind {
    /// Whether `text` is one valid value of this kind.
    pub fn accepts(self, text: &str) -> bool {
        if !token_ok(text) {
            return false;
        }
        match self {
            ArgKind::Name => name_ok(text, 31),
            ArgKind::Package => package_ok(text),
            ArgKind::DnsName => dns_name_ok(text),
            ArgKind::Port => matches!(canonical_number(text), Some(1..=65535)),
            ArgKind::Sha256 => sha256_ok(text),
            ArgKind::Number { min, max } => canonical_number(text).is_some_and(|n| n >= min && n <= max),
        }
    }
}

/// Why a request does not name a valid operation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum OpError {
    UnknownOperation,
    WrongArgumentCount { expected: usize, got: usize },
    /// The index, from 0, and the label of the argument that failed.
    BadArgument { index: usize, label: &'static str },
}

/// Checks an operation name and its arguments against the list.
pub fn validate<S: AsRef<str>>(name: &str, args: &[S]) -> Result<&'static Operation, OpError> {
    let op = find(name).ok_or(OpError::UnknownOperation)?;
    if args.len() != op.args.len() {
        return Err(OpError::WrongArgumentCount { expected: op.args.len(), got: args.len() });
    }
    for (index, (arg, (label, kind))) in args.iter().zip(op.args.iter()).enumerate() {
        if !kind.accepts(arg.as_ref()) {
            return Err(OpError::BadArgument { index, label });
        }
    }
    Ok(op)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_list_is_the_ten_operations_of_decision_bf() {
        let names: Vec<&str> = OPERATIONS.iter().map(|op| op.name).collect();
        assert_eq!(
            names,
            [
                "cell-create",
                "cell-destroy",
                "cell-caps",
                "egress-allow",
                "egress-deny",
                "tool-install",
                "tool-remove",
                "export-bundle",
                "snapshot-take",
                "snapshot-restore"
            ]
        );
        assert!(OPERATIONS.iter().all(|op| op.args.len() <= MAX_ARGS));
        for missing in ["run", "exec", "shell", "sh", "", "egress-allow ", "EGRESS-ALLOW"] {
            assert!(find(missing).is_none(), "{missing:?} must not be an operation");
        }
    }

    #[test]
    fn cell_names() {
        for good in ["a", "web1", "build-7", &"a".repeat(31)] {
            assert!(cell_ok(good), "{good:?}");
        }
        for bad in ["", "1a", "-a", "a-", "A", "a_b", "a.b", "a b", "a/b", "..", &"a".repeat(32), "ä"] {
            assert!(!cell_ok(bad), "{bad:?}");
        }
    }

    #[test]
    fn dns_names() {
        for good in ["example.org", "a.b.c.example", "xn--bcher-kva.example", "localhost", "h1.x9"] {
            assert!(ArgKind::DnsName.accepts(good), "{good:?}");
        }
        let long_label = format!("{}.org", "a".repeat(64));
        let long_name = format!("{}.org", ["abcdefgh"; 32].join("."));
        for bad in [
            "",
            ".",
            "example.org.",
            ".example.org",
            "example..org",
            "Example.org",
            "exa_mple.org",
            "-a.org",
            "a-.org",
            "10.0.0.1",
            "127.1",
            "0x7f000001",
            "example.123",
            "::1",
            "[::1]",
            "a b.org",
            "a/b.org",
            "a:80",
            "*.example.org",
            "bücher.example",
            long_label.as_str(),
            long_name.as_str(),
        ] {
            assert!(!ArgKind::DnsName.accepts(bad), "{bad:?}");
        }
    }

    #[test]
    fn ports_and_numbers() {
        for good in ["1", "443", "65535"] {
            assert!(ArgKind::Port.accepts(good), "{good:?}");
        }
        for bad in ["0", "65536", "080", "+80", "-1", "80 ", " 80", "8o", "", "99999999999999999999999"] {
            assert!(!ArgKind::Port.accepts(bad), "{bad:?}");
        }
        let cpu = ArgKind::Number { min: 1, max: 100 };
        assert!(cpu.accepts("100") && cpu.accepts("1"));
        assert!(!cpu.accepts("0") && !cpu.accepts("101") && !cpu.accepts("1e2"));
        assert_eq!(canonical_number("18446744073709551615"), Some(u64::MAX));
        assert_eq!(canonical_number("18446744073709551616"), None);
        assert_eq!(canonical_number("00"), None);
    }

    #[test]
    fn hashes_packages_and_tokens() {
        assert!(ArgKind::Sha256.accepts(&"0f".repeat(32)));
        assert!(!ArgKind::Sha256.accepts(&"0F".repeat(32)));
        assert!(!ArgKind::Sha256.accepts(&"0f".repeat(31)));
        assert!(ArgKind::Package.accepts("curl-8.9.1p0"));
        assert!(ArgKind::Package.accepts("g++"));
        assert!(!ArgKind::Package.accepts("../curl"));
        assert!(!ArgKind::Package.accepts("-rf"));
        assert!(!ArgKind::Package.accepts("curl;id"));
        for bad in ["", "-x", "a..b", "a b", "a\nb", "a\tb", "$(x)", "`x`", "a/b", "a\\b", "a\0b", "é", "a=b", "a:b"] {
            assert!(!token_ok(bad), "{bad:?}");
        }
        assert!(!token_ok(&"a".repeat(MAX_ARG_LEN + 1)));
        assert!(token_ok(&"a".repeat(MAX_ARG_LEN)));
    }

    #[test]
    fn validate_checks_name_count_and_each_argument() {
        assert!(validate("egress-allow", &["example.org", "443"]).is_ok());
        assert!(validate::<&str>("cell-destroy", &[]).is_ok());
        assert_eq!(validate("run", &["id"]).unwrap_err(), OpError::UnknownOperation);
        assert_eq!(
            validate("egress-allow", &["example.org"]).unwrap_err(),
            OpError::WrongArgumentCount { expected: 2, got: 1 }
        );
        assert_eq!(
            validate("egress-allow", &["example.org", "443", "x"]).unwrap_err(),
            OpError::WrongArgumentCount { expected: 2, got: 3 }
        );
        assert_eq!(
            validate("egress-allow", &["example.org", "http"]).unwrap_err(),
            OpError::BadArgument { index: 1, label: "port" }
        );
        assert_eq!(
            validate("cell-caps", &["512", "64", "200"]).unwrap_err(),
            OpError::BadArgument { index: 2, label: "cpu-percent" }
        );
    }
}
