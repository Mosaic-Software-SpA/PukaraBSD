// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Every hard cap of the proxy (suggestion S5) and the confinement strings,
//! in one place.

use std::time::Duration;

/// Longest request head accepted, terminator included.
pub const MAX_HEAD_BYTES: usize = 8 * 1024;
/// Time allowed for the whole request head to arrive.
pub const HEAD_TIMEOUT: Duration = Duration::from_secs(10);
/// Time allowed for connecting, over all candidate addresses together.
pub const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
/// A tunnel on which nothing moved for this long, in either direction, is
/// closed.
pub const IDLE_TIMEOUT: Duration = Duration::from_secs(120);
/// Time allowed for writing a refusal to the cell.
pub const REPLY_TIMEOUT: Duration = Duration::from_secs(5);
/// Tunnels served at once; one more is answered with 503.
pub const MAX_CONNECTIONS: usize = 64;
/// The largest value `--max-connections` accepts.
pub const MAX_CONNECTIONS_CEILING: usize = 1024;
/// Refusals (503) waiting to be written; beyond this the connection is
/// dropped without an answer and only counted.
pub const REFUSE_QUEUE: usize = 16;
/// Largest allow-list file read.
pub const MAX_ALLOW_FILE_BYTES: usize = 64 * 1024;
/// Most entries in one allow-list.
pub const MAX_ALLOW_ENTRIES: usize = 1024;
/// Most addresses of one name that are looked at.
pub const MAX_RESOLVED_ADDRS: usize = 16;
/// Size of the buffer of each relay direction.
pub const RELAY_BUFFER: usize = 16 * 1024;
/// After a refusal the proxy reads and discards at most this much, for at
/// most `DRAIN_TIMEOUT`, so that the answer is not lost to a reset.
pub const DRAIN_BYTES: usize = 64 * 1024;
pub const DRAIN_TIMEOUT: Duration = Duration::from_millis(500);
/// Longest cell name.
pub const MAX_CELL_NAME: usize = 32;

/// The caps that tests need to shorten. `Default` gives the constants above.
#[derive(Debug, Clone)]
pub struct Limits {
    pub head_timeout: Duration,
    pub connect_timeout: Duration,
    pub idle_timeout: Duration,
    pub max_connections: usize,
}

impl Default for Limits {
    fn default() -> Self {
        Limits {
            head_timeout: HEAD_TIMEOUT,
            connect_timeout: CONNECT_TIMEOUT,
            idle_timeout: IDLE_TIMEOUT,
            max_connections: MAX_CONNECTIONS,
        }
    }
}

/// What `serve` asks of `unveil(2)` and `pledge(2)` once the listener is
/// bound and the log is open. Written from the manual pages and from reading
/// `kern_pledge.c`; on OpenBSD 8.0 `smoke.sh` runs `serve` with them and no
/// violation.
pub struct Confinement {
    /// Permissions for the allow-list directory, which is read again for
    /// every connection. Nothing else is unveiled: the log is already open,
    /// and with "dns" the resolver's own files are opened by libc in a way
    /// that passes unveil.
    pub unveil_allow_dir: &'static str,
    /// "stdio": threads, the open log and its fsync. "inet": accept and
    /// connect. "dns": the resolver. "rpath": the allow-list.
    pub pledge: &'static str,
}

pub const CONFINEMENT: Confinement = Confinement { unveil_allow_dir: "r", pledge: "stdio inet dns rpath" };
