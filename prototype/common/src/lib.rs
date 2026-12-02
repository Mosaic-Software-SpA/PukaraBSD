// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../README.md.
//
// Copyright (c) 2026 Mosaic Software SpA
// SPDX-License-Identifier: ISC

//! Parts shared by the alpha prototypes: SHA-256, a hash-chained journal
//! (decision BG, plan 21) and wrappers for `pledge(2)` and `unveil(2)`.

pub mod journal;
pub mod sandbox;
pub mod sha256;

/// Lower-case hexadecimal of `bytes`.
pub fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push(DIGITS[(b >> 4) as usize] as char);
        out.push(DIGITS[(b & 15) as usize] as char);
    }
    out
}

/// Parses exactly 64 lower-case hexadecimal digits.
pub fn unhex32(text: &str) -> Option<[u8; 32]> {
    let raw = text.as_bytes();
    if raw.len() != 64 {
        return None;
    }
    let digit = |c: u8| match c {
        b'0'..=b'9' => Some(c - b'0'),
        b'a'..=b'f' => Some(c - b'a' + 10),
        _ => None,
    };
    let mut out = [0u8; 32];
    for (i, pair) in raw.chunks(2).enumerate() {
        out[i] = (digit(pair[0])? << 4) | digit(pair[1])?;
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hex_round_trip() {
        let digest = sha256::digest(b"abc");
        assert_eq!(unhex32(&hex(&digest)), Some(digest));
        assert_eq!(unhex32("zz"), None);
        assert_eq!(unhex32(&"A".repeat(64)), None);
    }
}
