# pukara-egress: a default-deny egress proxy for one cell

**PROTOTYPE of the alpha pass. Not to be merged as it is.** See [the rules for prototype code](../README.md). It was written without the specification that the [second audit](../../docs/plans/second-audit.md) (finding 15) asks for, and it does only a part of what that finding recommends. The part it does not do is listed below, at length, because that part is where the risk is.

## What it does

A cell has no route except to its proxy, and no DNS ([plan 26](../../docs/plans/26-ai-agent-safeguards.md), decision R). This program is that proxy, for one cell:

- It accepts one kind of request, `CONNECT host:port HTTP/1.1`, and nothing else.
- It allows the request only if `host:port` is, exactly, a line of the cell's allow-list. The list is empty until somebody adds a line. It is read again for every connection.
- It resolves the name itself, refuses every address that is internal (loopback, private, link-local and the like), and connects only to an address it has checked.
- It writes every decision to a hash-chained log before it acts on it.
- It then copies bytes both ways and looks at none of them.

One process serves one cell. There is no kernel cell label yet, so the cell's identity is the listener: whoever can reach the listening address is treated as that cell.

## Usage

```
pukara-egress serve --listen ADDR:PORT --cell NAME --allow-dir DIR --log FILE
                    [--max-connections N] [--allow-internal]
pukara-egress check LOGFILE
pukara-egress probe [--echo TEXT] PROXY-ADDR:PORT HOST:PORT
pukara-egress echo-server ADDR:PORT
```

- `serve` runs the proxy. `ADDR` is an address, not a name; port 0 picks a free port. It prints `listening on ADDR:PORT` and a line that starts with `confinement:`. The cell name is at most 32 characters from `a-z`, `0-9`, `-` and `_`.
- `--allow-internal` switches the internal-address rule off. It exists **only** so that tests can use 127.0.0.1. With it the proxy prints a warning on stderr at start and writes the same warning into the log.
- `check` verifies the chain of a log and prints the number of records and the head (the hash of the last record).
- `probe` and `echo-server` are **test helpers**, here so that `smoke.sh` needs neither `curl` nor `nc`. `probe` sends one CONNECT and prints the status line; it exits 0 only on 200. `echo-server` sends every byte back.

Exit status: 0 success, 1 failure, 2 wrong usage.

## The allow-list

The file is `DIR/NAME.allow`. One destination per line:

```
# model API
api.example.com:443
192.0.2.7:8443
[2001:db8::1]:443
```

- A line is `host:port`. Empty lines and lines that start with `#` are skipped. Spaces and tabs around a line are ignored. A comment behind a destination on the same line is an error.
- `host` is a DNS name in lower case: letters, digits, hyphens and dots; labels of 1 to 63 bytes that do not start or end with a hyphen; at most 253 bytes; no dot at the end. There are no wildcards. A match is exact: `example.com` does not allow `www.example.com`.
- A name whose last label is a number (`127.1`, `2130706433`, `0x7f000001`) is refused, in the list and in a request. The system resolver would read it as an address.
- `host` may be an address written out: IPv4 in dotted form, IPv6 in brackets, both in their canonical spelling. A request for an address is allowed only if the list holds that very address; the address of a listed name is not enough. The internal-address rule still applies to it.
- `port` is 1 to 65535.
- The file is replaced by writing a new file and renaming it over the old one (that is what the broker's worker does). The proxy opens it afresh for every connection, so a change holds from the next connection on, without a restart.
- **Fail closed.** If the file is missing, cannot be read, is not a regular file, is larger than 64 KiB, has more than 1024 entries, or has one line that does not parse, then nothing is allowed. A bad line is not skipped: it poisons the whole file, valid lines included.

## What is refused, and how

| Request | Answer | `reason` in the log |
|---|---|---|
| listed destination, address checked, connected | 200 | (an `allow` record) |
| more than the cap of connections at once | 503 | `too-many-connections` |
| a method other than CONNECT | 405 | `method-not-allowed` |
| not `METHOD target HTTP/1.x`, a bad `host:port`, a byte that cannot be in an HTTP head | 400 | `bad-request` |
| the peer stopped sending before the head ended | 400 | `incomplete-request` |
| head longer than 8 KiB | 431 | `request-too-large` |
| head not complete within 10 seconds | 408 | `request-timeout` |
| destination not on the list | 403 | `not-listed` |
| the list is missing or malformed | 403 | `allow-list-missing`, `allow-list-malformed`, ... |
| every address of the name is internal | 403 | `internal-address` |
| the name does not resolve | 502 | `resolve-failed` |
| no checked address accepts a connection | 502 | `connect-failed` |
| the log cannot be written | 500 | (nothing can be logged) |

Only the request line is looked at. Header lines are read as part of the head and dropped; the `Host` header is not compared with anything. Bytes that the cell sends behind the head belong to the tunnel and are passed on.

### Addresses that are refused

After the name is resolved, each address is classified (`src/addr.rs`). Refused: `0.0.0.0/8`, `10/8`, `100.64/10`, `127/8`, `169.254/16`, `172.16/12`, `192.0.0.0/24`, the three documentation ranges, `192.168/16`, `198.18/15`, `224/4`, `240/4`; `::`, `::1`, `fc00::/7`, `fe80::/10`, `fec0::/10`, `ff00::/8`, `2001:db8::/32`, Teredo, and everything outside `2000::/3`. An IPv4 address inside an IPv6 one (IPv4-mapped, NAT64 `64:ff9b::/96`, 6to4) is classified as that IPv4 address.

Addresses that pass are tried in order; the others are dropped and named in the log. The proxy connects to the address it classified and never resolves the name a second time, so a DNS server that answers differently the second time gains nothing (the rebinding rule of finding 15).

## The log

The log is a `pukara_common::journal`: one record per line, each chained to the one before by SHA-256. One process writes it, under a lock. Records:

| Kind | When | Fields |
|---|---|---|
| `start` | the proxy starts | `cell`, `listen`, `allow_internal`, `max_connections` |
| `warning` | `--allow-internal` is on | `cell`, `text` |
| `confinement` | after `unveil` and `pledge` | `cell`, `state` |
| `allow` | a request passed every rule and is connected; written and synced before the 200 | `conn`, `cell`, `peer`, `dest`, `addr`, and `skipped` (addresses dropped as internal) |
| `close` | an allowed tunnel ended | as `allow`, plus `up` and `down` (bytes from and to the cell), `ms`, `why` (`eof`, `idle`, `error`, `client-gone`) |
| `deny` | a rule said no | `conn`, `cell`, `peer`, `reason`, `status`, and where known `dest`, `addr`, `detail` |
| `fail` | the destination could not be resolved or reached | as `deny` |

Never logged: header lines, tunnel data, or any text of a request that did not parse. `dest` is written only after it passed the grammar above; for a wrong method the method is written, which is a short word of capital letters.

If an append fails, the proxy stops writing to the log and refuses every request from then on. A new start opens the log again and refuses to run on a log that does not verify.

## Hard caps

All in `src/limits.rs` (suggestion S5): request head 8 KiB; head timeout 10 s; connect timeout 10 s over all addresses of a name; idle timeout 120 s; 64 connections at once (`--max-connections`, at most 1024); 16 refusals queued above that, further ones dropped unanswered and counted; allow-list 64 KiB and 1024 entries; 16 addresses per name.

Each tunnel uses two descriptors and two threads. With the default cap the process needs about 140 open descriptors, more than the 128 that OpenBSD's `daemon` login class allows by default.

## Confinement

After the listener is bound and the log is open, `serve` calls `unveil` on the allow-list directory with `"r"`, locks the unveil list, and calls `pledge("stdio inet dns rpath")`. The strings are in one constant, `limits::CONFINEMENT`. If confinement exists and fails, the proxy does not start.

It was written from the manual pages. On 2026-12-02 it ran on OpenBSD 8.0 (amd64, the emulated builder guest, `scripts/alpha/build-userland.sh`): `smoke.sh` runs `serve` confined, a name resolved by the proxy included, with no pledge or unveil violation. `cargo test` runs the proxy inside the test process, unconfined. On every other system the calls do nothing, and the program says so: `confinement: NOT confined (pledge and unveil exist only on OpenBSD)`.

`check`, `probe` and `echo-server` are not confined.

## Tests

`cargo test` runs the unit tests (grammar, allow-list, request line, address classes for IPv4, IPv6 and IPv4 inside IPv6) and `tests/proxy.rs`, which starts real proxies on 127.0.0.1, each test with its own directory and ports. `sh smoke.sh target/release/pukara-egress` does the same from a shell with the built binary. Neither uses the network beyond 127.0.0.1 or needs root.

## What this prototype does not do

Finding 15 of the second audit recommends a proxy that always ends TLS, strips and adds credentials, and matches method and path for every destination. That needs a TLS library, and the prototypes use the Rust standard library only. So this is the second, smaller option of that finding (host names only), plus the address rule of the first. In full:

- **It does not end TLS.** It sees the host name and port of the CONNECT line and nothing inside the tunnel. It cannot tell a download from an upload.
- **Data can leave to any allowed host.** A cell that may reach a package mirror, a model API or a code host can send the whole workspace there, if that host accepts it. The allow-list limits where data can go, not whether it goes.
- **It does not check that the tunnel carries TLS, or which name is inside it.** Any protocol passes. The name in the CONNECT line and the name in the TLS hello (SNI) can differ, and a server that hosts many names behind one address (a CDN) may then serve a name that is not on the list.
- **It holds no credentials and removes none.** Decision R says secrets never enter a cell and the proxy puts the real credential in. This proxy cannot, so a cell that needs a credential must hold it. It also cannot remove a credential the cell supplies: an agent can send an attacker's own key to an allowed API and upload to the attacker's account there.
- **No matching of method or path.** A mirror cannot be made read-only; a code host cannot be limited to named repositories.
- **One process per cell, identity by listener only.** Nothing checks who connects. If two cells can reach one listener, they share one allow-list. Keeping each cell to its own listener is the job of the routing domain and pf, which the alpha does not set up.
- **DNS answers are trusted.** No DNSSEC, no pinning. Whoever controls the answer for a listed name chooses the public address the cell talks to. Names are resolved by the system resolver, with its timeouts, not ours: a slow resolver holds a connection slot until it gives up.
- **The host's own public addresses are not refused.** The classifier knows the reserved ranges. It does not know which global addresses belong to this machine; the standard library cannot list them.
- **No rate limit and no byte budget.** A tunnel may carry any amount for any time, as long as it is not idle for 120 seconds.
- **An open tunnel is not cut when its line is removed from the list.** Removal holds for new connections.
- **The log has no size limit and no rotation, and its head is not anchored.** Every refusal is a synced record, so a cell can make the log grow as fast as the disk syncs. Cutting records off the end is not detected (the journal's stated limit; finding 14).
- **No HTTP proxying for plain `http://` requests,** no HTTP/2 or HTTP/3 CONNECT, no proxy authentication, no PROXY protocol, no UDP.
- **No reload signal and no clean shutdown.** The process is stopped by killing it; a tunnel open at that moment gets no `close` record.
- **Confinement is untested** (above).
