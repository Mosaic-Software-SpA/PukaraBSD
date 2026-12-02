# pukara-broker: counted approvals for typed operations

PROTOTYPE of the alpha pass. Not to be merged as it is: see
[../README.md](../README.md). It was written on Linux. Its tests and
`smoke.sh` pass on OpenBSD 8.0 in the builder guest (see "Confinement").

This is the "counted authorization" of [plan 26](../../docs/plans/26-ai-agent-safeguards.md)
in its smallest form: a requester asks for a number of attempts of one typed
operation, a person signs a text that says how many they allow, and the broker
runs a fixed worker at most that many times. It follows decisions BF (a closed
list of operations), BG (a hash-chained journal, written before each
dispatch), BI (the approval names the worker by its hash) and BJ (workers with
one commit point).

Rust, standard library only, no `unsafe` in this crate. It uses
`../common` for SHA-256, the journal, `pledge` and `unveil`. Signatures are
checked by running `/usr/bin/ssh-keygen -Y verify`.

## Build, test, try

```
cargo test                                  # 53 tests; needs ssh-keygen, no network, no root
cargo build --release
sh smoke.sh target/release/pukara-broker    # the binary, end to end
```

A session by hand, with the broker running in another terminal:

```
B=target/release/pukara-broker
$B serve --state /var/pukara/broker --signers /etc/pukara/signers --workers /etc/pukara/workers

$B client --state /var/pukara/broker request web1 egress-allow 3 600 example.org 443
#   ok id=r3-7953c8288afc292c requested=3 expires=1796175730 file=/var/pukara/broker/requests/r3-7953c8288afc292c.request
$B approval-text --state /var/pukara/broker r3-7953c8288afc292c 2 > /var/pukara/broker/requests/r3-7953c8288afc292c.approval
#   read it, then sign exactly that file:
ssh-keygen -Y sign -f KEY -n pukara-approval-v1 /var/pukara/broker/requests/r3-7953c8288afc292c.approval
$B client --state /var/pukara/broker approve r3-7953c8288afc292c 2 /var/pukara/broker/requests/r3-7953c8288afc292c.approval.sig
$B client --state /var/pukara/broker dispatch r3-7953c8288afc292c     # twice; the third is refused
$B check /var/pukara/broker/journal
```

The signers file is an `ssh-keygen` allowed-signers file. The broker looks up
the identity `approver` and the namespace `pukara-approval-v1`, so a line is:

```
approver namespaces="pukara-approval-v1" ssh-ed25519 AAAA...
```

## Commands of the binary

| Command | What it does |
|---|---|
| `serve --state DIR --signers FILE --workers FILE [--timeout SECONDS]` | Runs the broker on `DIR/broker.sock`. The time limit of a worker is 30 seconds unless `--timeout` (1 to 3600) says otherwise. |
| `client --state DIR WORD...` | Sends the words as one line to the socket, prints the reply. Exit 0 for `ok`, 1 for `refused`, 2 for anything else. |
| `approval-text --state DIR ID APPROVED-COUNT` | Prints the text to sign for that count, from `DIR/requests/ID.request`. Needs no running broker. |
| `check JOURNAL` | Verifies the hash chain; prints the number of records and the head hash; exit 1 and `DOES NOT VERIFY` otherwise (second audit, finding 14: "no checker"). |
| `repair JOURNAL` | Cuts an unfinished last record off a journal, which is what a crash in the middle of a write leaves. Refuses a journal that is wrong in any other way. The broker never does this by itself: the same bytes can be made by hand, so a person decides. |
| `sha256 FILE` | Prints the SHA-256 of a file, for writing the workers table. |

## The protocol

A Unix stream socket, `DIR/broker.sock`, mode 0600, inside a state directory
that must be mode 0700 (the broker refuses to start otherwise). One connection
carries one request line and one reply. The broker has one thread.

A request line is words of printable ASCII, separated by exactly one space,
ended by a newline, at most 8 KiB, and the whole line has 5 seconds to arrive.
A control character, a tab, a byte above 0x7e, a doubled space, a missing
newline or anything after the newline is refused as `malformed` before any
word is looked at.

A reply is `ok key=value ...` or `refused CODE words...`, sometimes followed by
more lines.

| Line | Reply on success | Notes |
|---|---|---|
| `request CELL OP COUNT TTL-SECONDS ARG...` | `ok id=ID requested=N expires=T file=PATH`, then the canonical request | COUNT 1..=1000, TTL 1..=86400. Approves nothing. |
| `approve ID APPROVED-COUNT SIGNATURE-FILE-PATH` | `ok id=ID approved=N left=N key=SHA256:...` | APPROVED-COUNT 1..=requested. The path must be absolute and inside the state directory. |
| `dispatch ID` | `ok id=ID status=S left=N`, then `out: ` and `err: ` lines of the worker | `ok` means an attempt was spent, not that the worker succeeded. S is `exit:N`, `signal:N`, `timeout`, `spawn-failed` or `worker-changed`. |
| `revoke ID` | `ok id=ID state=revoked` | Stops later attempts. Does not interrupt a worker. |
| `status ID` | `ok id=ID state=S cell=... operation=... requested=N approved=N left=N expires=T boot-epoch=E unfinished=yes/no last=S` | S is `requested`, `approved`, `exhausted`, `expired`, `revoked` or `void`. |

Refusal codes: `malformed`, `unknown-operation`, `bad-argument`,
`not-available`, `too-many-open`, `unknown-request`, `void-epoch`,
`not-approved`, `already-approved`, `over-count`, `bad-signature`, `replay`,
`expired`, `revoked`, `exhausted`, `worker-changed`, `signers-changed`,
`internal`, `broker-failed`.

CELL is a lower-case name: a letter, then letters, digits and hyphens, at most
31 characters, no hyphen at the end. Every ARG is first held to one rule:
letters, digits and `. _ + -`, at most 253 characters, no `..`, no leading
`-`. Then the operation's own rule for that argument applies. At most 8
arguments.

## Operations (decision BF)

The list is compiled in. Anything else is `unknown-operation`. There is no
operation that runs a command, and no shell is involved in the broker.

| Operation | Arguments after the cell |
|---|---|
| `cell-create` | PROFILE: a name |
| `cell-destroy` | none |
| `cell-caps` | MEMORY-MB 16..=1048576, PROCESSES 1..=4096, CPU-PERCENT 1..=100 |
| `egress-allow` | HOST PORT |
| `egress-deny` | HOST PORT |
| `tool-install` | PACKAGE |
| `tool-remove` | PACKAGE |
| `export-bundle` | the bundle's SHA-256, 64 hexadecimal digits |
| `snapshot-take` | LABEL: a name |
| `snapshot-restore` | the snapshot's SHA-256 |

HOST is a DNS name in lower case: labels of letters, digits and hyphens, 1 to
63 characters, no hyphen at either end of a label, 253 characters in all, no
trailing dot, and the last label starts with a letter, so no form of an IP
address passes. PORT is 1..=65535. Numbers are written one way only: digits,
no sign, no leading zero.

Only `egress-allow` and `egress-deny` have a worker in this directory. An
operation with no line in the workers table is refused with "not available in
the alpha".

## The request and the approval text

`request` writes the canonical request to `DIR/requests/ID.request` (mode
0600) and to the journal:

```
format: pukara-request-v1
broker: 65ac899a97f3b5766a5c7b832f61f6c2
boot-epoch: 1
sequence: 3
nonce: c24d00193137130e58894484cfec723e
cell: web1
operation: egress-allow
arg: example.org
arg: 443
requested-count: 3
expires: 1796175730
binding: content
worker-sha256: 7c939888676e8fb0f6f0055e50bad88fe21e78e0005ee3bf1e01f69b4505fd27
worker-dir: /var/pukara/egress
```

The request id is `r`, the journal sequence number of the request, `-`, and
the first 16 hexadecimal digits of the SHA-256 of that text. The sequence
number makes it unique within a journal; the nonce, 16 bytes from
`/dev/urandom`, makes it unguessable.

The approval text is what a person signs. It is a function of the canonical
request and the approved count, and nothing else:

```
format: pukara-approval-v1
broker: 65ac899a97f3b5766a5c7b832f61f6c2
boot-epoch: 1
request-id: r3-7953c8288afc292c
request-sha256: 7953c8288afc292c0f4967b4ac793a5569d3fc87c6fc2b212bd1244e71d90a8e
nonce: c24d00193137130e58894484cfec723e
cell: web1
operation: egress-allow
arg: example.org
arg: 443
requested-count: 3
approved-count: 2
expires: 1796175730
binding: content
worker-sha256: 7c939888676e8fb0f6f0055e50bad88fe21e78e0005ee3bf1e01f69b4505fd27
worker-dir: /var/pukara/egress
```

Each line is `key: value` and ends with a newline. The order is fixed. There
is one `arg:` line for each argument, none if there are none. `broker` is the
instance id, made once at the first start and kept in the first journal
record. `expires` is absolute Unix time, set when the request is made.
`worker-dir` is `-` when the workers table gives no directory.

`approval-text` computes the text from the request file. `approve` computes it
from the journal. A test checks that the bytes are the same. If the request
file was altered, the two texts differ and the signature does not verify.

`approve` copies the signature to a file of its own, runs
`/usr/bin/ssh-keygen -Y verify -f SIGNERS -I approver -n pukara-approval-v1 -s COPY`
with the approval text on standard input, an empty environment and no shell,
and accepts exit status 0 only.

## State and crash rules (decision BG)

All state is `DIR/journal`. Each change is one record, and the tables in
memory change only by applying a record that is already on disk; the same code
applies records at a restart.

| Record | Written when |
|---|---|
| `init` | once, first record: the instance id |
| `boot` | at every start: the next epoch number, the SHA-256 of the signers file and of the workers table |
| `request` | a valid request arrived |
| `approve` | a signature verified: the count, the SHA-256 of the signature file and of the approval text, the key's fingerprint as `ssh-keygen` printed it |
| `reserve` | one attempt is taken; written and synced before the worker starts |
| `result` | the worker ended: its status |
| `revoke` | a request was revoked |
| `deny` | `approve` or `dispatch` was refused for a known request of the running epoch |

- A `reserve` is never undone. A failed worker, a timeout, a worker that could
  not start, and a `reserve` with no `result` after it (the broker died in
  between) all leave the attempt spent.
- Every start begins a new epoch. A request or approval of an earlier epoch is
  void: `approve`, `dispatch` and `revoke` refuse it with `void-epoch`. An
  approval never outlives the broker process.
- A signature file and an approval text are each accepted once. The journal
  keeps their hashes, so the same signature is refused after a restart as
  well (`replay`).
- If the journal does not verify, or holds a record that does not follow from
  the ones before it (a `reserve` with no approval, an unknown kind, a `boot`
  that skips a number), `serve` does not start and says to run `check`.
- If a journal write fails while the broker runs, every later command that
  would change state is refused with `broker-failed` until a restart.
- At most 256 requests of the running epoch may be open at once.
- The signers file may not change while the broker runs: `approve` hashes it
  again and refuses with `signers-changed` if it differs from the start.

## Workers (decisions BI and BJ)

The workers table has one line for each operation that is available:

```
OP SHA256HEX /abs/path [/abs/dir]
```

Blank lines and lines that start with `#` are skipped. The path and the
optional directory are plain absolute paths (letters, digits, `. _ / + -`, no
`..`). The path may not go through a symbolic link. The table is read once, at
the start.

At `request` the hash from the table goes into the canonical request, and so
into the signed text. At `dispatch` the broker hashes the worker file and
compares it with the table and with the approval, before the attempt is taken
(a mismatch then costs nothing and is refused as `worker-changed`) and once
more after it (a mismatch then costs the attempt; status `worker-changed`).

The worker is started by its path, with:

- arguments: the directory from the table if there is one, then the cell, then
  the validated arguments;
- an environment of exactly `PATH=/usr/bin:/bin`;
- standard input from `/dev/null`;
- the working directory `/` (the broker moves there at its start);
- a time limit, after which it is killed;
- the first 64 KiB of standard output and of standard error kept, the rest
  read and dropped.

`workers/egress-allow.sh` and `workers/egress-deny.sh` add and remove the line
`HOST:PORT` in `DIR/CELL.allow`, where DIR is `/var/pukara/egress` unless the
table names another. They check their arguments again. They write a temporary
file in the same directory and rename it over the list, so the rename is the
one commit point.

## Confinement

After the journal is open and the socket is bound, `serve` unveils the state
directory `rwc`, the signers file `r`, the workers table `r`,
`/usr/bin/ssh-keygen` `x`, each worker `rx`, `/bin/sh` `x` and `/dev/null`
`rw`, locks the list, and pledges
`stdio rpath wpath cpath flock unix proc exec` with no execpromises. The
strings are `PLEDGE_PROMISES` and `PLEDGE_EXECPROMISES` in `src/server.rs`,
and the unveil list is in `confine` next to them. `serve` prints to standard
error whether it is confined; on Linux it prints `NOT confined`.

**Run on OpenBSD 8.0 once, unchanged.** On 2026-12-02 `smoke.sh` ran `serve`
confined in the builder guest (`scripts/alpha/build-userland.sh`), through
`ssh-keygen -Y verify` and both shell workers, with no pledge or unveil
violation. That shows the promises and paths are enough for the smoke test.
It does not show they are the fewest: nothing was taken away to see what
breaks. `cargo test` drives the broker as a library, unconfined. From reading
the kernel source in `openbsd-src`, not yet tried:

- `flock` can probably go: the journal lock is taken before the pledge.
- The workers table is not read again after the start, so its unveil can go.
- `/bin/sh` is probably not needed: the lookup of a script's interpreter
  bypasses unveil (`check_exec` in `sys/kern/kern_exec.c`, `EXEC_INDIR`). With
  it on the list, the broker could run `/bin/sh` directly.
- With no execpromises, execve drops the pledge and empties the unveil list
  (`sys/kern/kern_exec.c`). So `ssh-keygen` and every worker run unconfined
  unless they confine themselves. With execpromises set, the child keeps the
  broker's locked unveil list, and could then not reach its own files or
  `/usr/libexec/ld.so`. Plan 26 step 4 asks for execpromises; this is why the
  prototype does not set them.
- chdir(2) needs read access to the target, so a child cannot move to `/`
  under the broker's unveil list. The broker moves to `/` before it confines
  itself, and children inherit that.

## What this prototype does not do

About who is asking and who is approving:

- **No cell identity from the kernel.** CELL is whatever the caller writes.
  Anyone who can connect to the socket can request, dispatch and revoke, for
  any cell and for any request id they know. The socket is mode 0600, so that
  is every process of the broker's user. The broker does not look at the
  peer's credentials.
- **Approvals are not tied to a session or a job.** Plan 26 asks for
  approvals that are "non-transferable to unrelated jobs". Here whoever knows
  the id can spend the attempts.
- **No separate approval channel.** `approve` arrives on the same socket as
  `request`. What keeps a requester from approving is only that it has no
  enrolled key.
- **No FIDO2 flag checks.** Nothing checks user presence or user
  verification. Any key type in the signers file is accepted; the tests use a
  software Ed25519 key. `ssh-keygen -Y verify` does not let a caller require
  the user-verification flag for a plain key (`usr.bin/ssh/sshsig.c` checks it
  only for a certificate that carries `verify-required`).
- **The approval text is not shown on a trusted display.** A person runs
  `approval-text` in an ordinary terminal and reads a file that the broker's
  user can write. Nothing ties what they saw to what they signed except their
  own reading.
- **The signature is handed over as a file inside the state directory.** So
  the approver needs write access there, which in the alpha means the
  broker's own user.
- **No rate limit on approvals**, no second mechanism (decision BH), no
  standing policy (decision BK).

About the state:

- **No TPM anchor.** The chain shows a changed, removed or reordered record.
  It does not show records cut off the end, or the whole journal put back from
  an older disk image. One test cuts a `reserve` off the end and the broker
  starts. What limits the damage is the epoch rule and the nonce: after any
  restart nothing from before can be approved or dispatched, and an old
  signature fits only the request that carries its nonce. What is lost is the
  evidence, and the list of signatures already used.
- **The broker's own files are ordinary files** (second audit, finding 19).
  Root, or the broker's user, can edit the signers file, the workers table and
  the journal, or trace the process. The broker only records the hashes of
  the signers file and the workers table in each `boot` record.
- **The journal only grows**, and all of it is read into memory at each
  start. There is no rotation. Old request files are never removed.
- **A requester can make the journal grow.** Each valid request and each
  refused `approve` or `dispatch` for a known request is one synced record.
  The limit of 256 open requests bounds the tables, not the journal.
- **A journal whose last line was cut short by a crash does not open**, and
  there is no repair tool. The broker cannot tell that case from tampering.
- **`check` on the journal of a running broker** reads without the lock and
  could see a half-written line.
- **Expiry uses the system clock** for the signed time, and the monotonic
  clock inside one run. There is no trusted time. The expiry is set at the
  request; the approver cannot shorten it.

About workers:

- **The hash-to-exec window.** The broker hashes the worker file and then
  starts it by path. OpenBSD has no `fexecve`, so the file can be replaced
  between the two. Until load-time verification exists, the only protection is
  a path that nobody else can write.
- **Only the worker file is hashed.** For a script that is not much: the
  interpreter and every program it runs from `PATH` are not covered. Both
  shipped workers are `sh` scripts.
- **Workers are not confined and not separated.** They run as the broker's
  user, with no pledge and no unveil of their own, and hold no privilege the
  broker lacks.
- **A time limit kills only the worker itself.** A process that the worker
  started lives on. The standard library cannot signal a process group and
  this crate has no `unsafe`. If such a process keeps the output pipe open,
  the broker stops waiting for output after one second.
- **Revoking does not stop a running worker**, and with one thread a `revoke`
  is not even read until the worker ends. A stop before the commit point
  (decision BJ) is not implemented.
- **Worker output goes back to the caller.** Up to 64 KiB of each stream,
  with every byte that is not printable ASCII replaced by `?`. That is a
  channel from a worker to whoever dispatched.
- **Eight of the ten operations have no worker.**
- **`egress-allow` approves a name, not an address.** What the name resolves
  to later is not bound.
- **Only binding by content** (decision BI, option 1). The other two modes do
  not exist.
- **The shipped workers do not sync** the file or the directory before or
  after the rename.

About the broker itself:

- **One thread.** A dispatch blocks every other caller for up to the time
  limit of the worker. A client that connects and sends nothing holds the
  broker for 5 seconds.
- **No handling of signals.** A killed broker leaves its socket file (the
  next start removes it) and may leave a worker running.
- **Confinement tested by the smoke test only.** See "Confinement".

## The second audit, findings 18 to 21

- **18, what a signature binds: the first option, in part.** The signed text
  is defined by the protocol and carries a fixed namespace, the broker
  instance, the boot epoch, a fresh value, the request digest, the approved
  count, the expiry and the binding mode. Not done: the "machine's identity"
  is a random number in the journal, not anything of the hardware; and "one
  key for each role" is not enforced, beyond what `namespaces=` in the signers
  file gives.
- **19, the broker's state: not addressed.** The first option needs the
  machine record and the TPM. See "The broker's own files are ordinary
  files".
- **20, operator operations: not addressed.** There is one list, the one a
  cell may request. Enrolling a key or changing the workers table is done by
  editing a file and restarting the broker, with no approval and no count.
- **21, the standing policy: none exists.** Every operation needs a
  signature. That is what the second option of the finding describes, not the
  first.
