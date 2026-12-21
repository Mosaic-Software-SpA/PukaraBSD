# Broker protocol

**Status:** Draft written during the alpha pass on 2026-12-02, beside prototype code; not yet reviewed under decision Z, and without the protocol model decision BT asks for. It describes what the prototype does and what the design still needs.

It is the "broker protocol" of decision AO. The code is `prototype/broker/` (Rust, standard library only) and `prototype/common/src/journal.rs`. Where this text says "the prototype", it means that code as committed on 2026-12-02. It has not run on OpenBSD. Function names below are where a rule is enforced; line numbers would go stale.

## Purpose
A cell asks for a number of attempts of one typed operation. A person signs a text that says how many they allow. The broker runs a fixed worker at most that many times. This is the counted authorization of [plan 26](../plans/26-ai-agent-safeguards.md) in its smallest form. It follows decisions BF (a closed list of operations), BG (a hash-chained journal, written before each dispatch), BI (the approval names the worker by hash) and BJ (workers with one commit point), and D10 (a separate, fail-closed broker).

## Terms
- **Request:** a record that a cell wants N attempts of one operation with exact arguments. It approves nothing. It has an id, a nonce and an expiry, and is void after the broker restarts.
- **Approval:** a person's signature over the approval text for a request and a count M, 1 to N. One approval per request.
- **Attempt:** one run of the worker. Taking one is a `reserve` record. It is never given back (rule 1).
- **Epoch:** the number of the broker's start, counted in the journal. A request belongs to the epoch it was made in. Only requests of the running epoch can be approved, dispatched or revoked.
- **Instance:** 32 hexadecimal digits made once, at the first start, and kept in the first journal record. It is not an identity of the machine.
- **Worker:** the fixed program for one operation, named in the workers table with its SHA-256.
- **Signers file:** an `ssh-keygen` allowed-signers file. **Workers table:** one line for each operation that can run. Both are read at the start and named in the `boot` record by hash.
- **Journal:** the one file of state. Its record kinds are in "The journal".

## Transport
- A Unix stream socket `DIR/broker.sock`, mode 0600, in a state directory `DIR` that must be mode 0700 (the broker will not start otherwise). One connection carries one request line and one reply. One thread serves all connections in turn.
- A request line is words separated by exactly one space and ended by one newline. A byte is allowed if it is a space or printable ASCII (0x21 to 0x7e). At most 8192 bytes with the newline. The whole line must arrive within 5 seconds. Nothing may follow the newline. A reply is written within 5 seconds of the client taking it.
- A tab, a control character, a byte above 0x7e, an empty word (doubled, leading or trailing space), a missing newline, a longer line, or a second line is `refused malformed`, before any word is read. A line with a word count that fits no command is `malformed` as well.
- A reply is `ok key=value ...` or `refused CODE free text`, then a newline, sometimes followed by more lines. The free text is for people; only the code is part of the protocol.
- Numbers are written one way: digits, no sign, no leading zero, at most 20 digits.
- The `client` command joins its words with one space, sends them, prints the reply, and exits 0 for `ok`, 1 for `refused`, 2 for anything else.

## The commands
CELL is a name: a lower-case letter, then lower-case letters, digits and hyphens, at most 31 characters, no hyphen at the end. Each ARG must first pass one rule: ASCII letters, digits and `. _ + -`, 1 to 253 characters, no `..`, no leading `-`. The operation's own grammar then applies (next section). At most 8 arguments.

| Command | Reply on success |
|---|---|
| `request CELL OP COUNT TTL ARG...` | `ok id=ID requested=N expires=T file=PATH`, then the canonical request (below) as further lines |
| `approve ID COUNT SIGFILE` | `ok id=ID approved=N left=N key=SHA256:...` |
| `dispatch ID` | `ok id=ID status=S left=N`, then `out: ` lines, then `err: ` lines |
| `revoke ID` | `ok id=ID state=revoked` |
| `status ID` | `ok id=ID state=S cell=C operation=O requested=N approved=N left=N expires=T boot-epoch=E unfinished=yes\|no last=S` |

- `request`: COUNT is 1 to 1000. TTL is 1 to 86400 seconds; `expires` is the broker's clock now plus TTL, as Unix time. The broker writes the canonical request to `DIR/requests/ID.request` (mode 0600, synced) and then the `request` record. The id is `r`, the journal sequence number of the request record, `-`, and the first 16 hexadecimal digits of the SHA-256 of the canonical request. ID has this shape everywhere it is read (`id_ok`); anything else is `malformed`.
- `approve`: COUNT is 1 to the requested count. SIGFILE is a plain absolute path (letters, digits and `. _ / + -`, at most 1024 characters, no `..`, no `//`) that starts with the state directory's path. The file is at most 16 KiB. `left` equals `approved`.
- `dispatch`: `ok` means an attempt was spent. It does not mean the worker succeeded. S is `exit:N`, `signal:N`, `timeout`, `spawn-failed` or `worker-changed`. `left` counts attempts after this one. The reply carries ` output=truncated` if output was dropped or not waited for, and ` result=not-recorded` if the `result` record could not be written. Each of the first 64 KiB of the worker's standard output and standard error becomes lines with the prefix `out: ` or `err: `; every byte that is not a space or printable ASCII becomes `?`. Output is not part of the contract beyond that.
- `revoke`: stops later attempts. It does not stop a running worker, and the single thread does not read it until the worker has ended.
- `status`: changes nothing. S is `requested`, `approved`, `exhausted`, `expired`, `revoked` or `void`, tested in the order void, revoked, expired, requested, exhausted, approved. `last` is the status of the last finished attempt, or `-`.

### Refusal codes
"Written" means the refusal also becomes a `deny` record (only for a known request of the running epoch).

| Code | Where | Written |
|---|---|---|
| `malformed` | any; also a bad id or a bad signature path | no |
| `unknown-operation` | request | no |
| `bad-argument` | request (cell, argument count or grammar, COUNT, TTL); approve with COUNT 0 | no |
| `not-available` | request, when the workers table has no line for the operation; dispatch, the same, if it ever happens | dispatch only |
| `too-many-open` | request: 256 requests of this epoch are neither revoked, expired nor used up | no |
| `unknown-request` | approve, dispatch, revoke, status | no |
| `void-epoch` | approve, dispatch, revoke: the request is of an earlier epoch | no |
| `not-approved` | dispatch | yes |
| `already-approved` | approve | yes |
| `over-count` | approve: COUNT above the requested count | yes |
| `bad-signature` | approve: the file cannot be read (not written); `ssh-keygen` did not accept it (written) | partly |
| `replay` | approve: the signature file's hash was accepted before (not written); the approval text's hash was (written) | partly |
| `expired` | approve, dispatch | yes |
| `revoked` | approve, dispatch (written); revoke of a revoked request (not written) | partly |
| `exhausted` | dispatch: no attempt left | yes |
| `worker-changed` | dispatch, before an attempt is taken: the table differs from the request, or the file's hash does | yes |
| `signers-changed` | approve: the signers file differs from its hash at the start | yes |
| `internal` | request: no random bytes, or the request file could not be written | no |
| `broker-failed` | request, approve, dispatch, revoke, after a journal write failed. `status` still answers | no |

## Operations (decision BF)
The list is compiled in. There is no operation that runs a command. After the cell, each takes exactly these arguments.

| Operation | Arguments |
|---|---|
| `cell-create` | PROFILE: a name (lower-case letter, then letters, digits, hyphens; at most 31; no trailing hyphen) |
| `cell-destroy` | none |
| `cell-caps` | MEMORY-MB 16..1048576, PROCESSES 1..4096, CPU-PERCENT 1..100 |
| `egress-allow`, `egress-deny` | HOST, PORT 1..65535 |
| `tool-install`, `tool-remove` | PACKAGE: at most 64 characters of lower-case letters, digits and `. _ + -`, starting with a letter or digit |
| `export-bundle` | the bundle's SHA-256: 64 lower-case hexadecimal digits |
| `snapshot-take` | LABEL: a name |
| `snapshot-restore` | the snapshot's SHA-256 |

HOST is a lower-case DNS name: labels of 1 to 63 letters, digits and hyphens, no hyphen at either end of a label, at most 253 characters, no trailing dot. The last label starts with a letter, so no spelling of an IP address passes. A request for an operation with no line in the workers table is `not-available`. Only `egress-allow` and `egress-deny` have a worker in the prototype.

## What a person signs
### The canonical request
The file `DIR/requests/ID.request`, and the lines after `ok` in the reply to `request`. Each line is `key: value` ended by a newline, in this order. There is one `arg:` line for each argument and none if there are none.

```
format: pukara-request-v1
broker: INSTANCE
boot-epoch: N
sequence: N
nonce: 32 hexadecimal digits, 16 bytes from /dev/urandom
cell: CELL
operation: OP
arg: ARG
requested-count: N
expires: UNIX-TIME
binding: content
worker-sha256: 64 hexadecimal digits
worker-dir: DIR-OR-DASH
```

`worker-dir` is the directory the workers table hands to the worker, or `-`. `binding` is always `content` (decision BI, option 1).

### The approval text
The bytes the person signs. They are a function of the canonical request and the approved count M, and of nothing else.

```
format: pukara-approval-v1
broker: INSTANCE
boot-epoch: N
request-id: ID
request-sha256: SHA-256 of the canonical request, hexadecimal
nonce: the request's nonce
cell: CELL
operation: OP
arg: ARG
requested-count: N
approved-count: M
expires: UNIX-TIME
binding: content
worker-sha256: HEX
worker-dir: DIR-OR-DASH
```

Every field of the request is in it, so a signature fits one request, one count, one worker and one epoch. The tool `approval-text --state DIR ID M` prints it from the request file. It parses the file strictly, requires the text to be the canonical one and the id to match its hash, and needs no running broker. `approve` computes the same bytes from the journal. A test checks that the two agree.

### Signing and checking
- The person signs with `ssh-keygen -Y sign -f KEY -n pukara-approval-v1 FILE`, where FILE holds exactly the printed text. The namespace `pukara-approval-v1` is fixed (second audit, finding 18).
- The broker copies the signature bytes into `DIR/verify.sig`, then runs `/usr/bin/ssh-keygen -Y verify -f SIGNERS -I approver -n pukara-approval-v1 -s DIR/verify.sig` by absolute path, with no shell and an empty environment, the approval text on standard input, and a limit of 10 seconds. It accepts exit status 0 and nothing else, then deletes the copy. Verifying a copy means the bytes recorded by hash are the bytes checked.
- The identity is the fixed word `approver`. Every key on a line for it in the signers file may approve. The key's fingerprint is taken from the output (the first word that starts with `SHA256:` and has only base64 characters), or `unknown`, and goes into the `approve` record.
- Order of the checks in `approve`: broker running; id shape; COUNT at least 1; the signature file read; its hash not used before; the request known; its epoch is the running one; not approved and not revoked; not expired; COUNT not above the request; the signers file unchanged; the text's hash not used before; `ssh-keygen` accepts. Then the `approve` record is written.

## The journal
One file, `DIR/journal`, mode 0600, one record a line:

```
SEQ TAB UNIX-TIME TAB KIND TAB key=value;key=value TAB HASH
```

SEQ starts at 1 and rises by one. HASH is the SHA-256, in hexadecimal, of the previous record's hash (64 zeros for the first), a newline, and the line up to the last tab. KIND and keys are 1 to 64 of `a-z 0-9 - _`. A value is percent-encoded (lower-case hexadecimal) except letters, digits and `. _ : / @ + , -`. A line is at most 64 KiB. The file is opened with an exclusive lock, so a second broker on the same state fails with "in use". The time is the system clock when the record was written; the chain does not depend on it.

| Kind | Fields | Written |
|---|---|---|
| `init` | `instance`, `format=1` | first record of a new journal |
| `boot` | `epoch`, `signers-sha256`, `workers-sha256` | at every start; epoch is the previous one plus one |
| `request` | `id`, `epoch`, `cell`, `op`, `argc`, `args` (joined by one space), `count`, `expires`, `nonce`, `worker-sha256`, `worker-dir`, `digest` | a valid request arrived |
| `approve` | `id`, `count`, `signature-sha256`, `text-sha256`, `binding`, `namespace`, `key` | a signature verified |
| `reserve` | `id`, `left` (attempts left after this one) | one attempt is taken |
| `result` | `id`, `status` | the worker ended |
| `revoke` | `id` | a request was revoked |
| `deny` | `id`, `action` (`approve` or `dispatch`), `code` | a refusal in the table above |

The broker keeps no state outside the journal. Each change is one record, appended and synced, and then applied to the tables in memory by the same function (`Tables::apply`) that applies every record at a start. At a start the broker reads the whole journal, verifies the chain, applies each record, and refuses to start if one does not follow from those before it (a `reserve` with no approval, a `boot` that skips a number, an unknown kind, a request whose id or digest does not match its fields). Then it writes `boot`.

Order of writes, for `dispatch` (`reserve`, `dispatch`):
1. All checks pass, including the workers table and the hash of the worker file (rule 9).
2. The `reserve` record is written and synced. Only then does `reserve` return.
3. The worker file is hashed again. If it differs, nothing runs and the status is `worker-changed`.
4. The worker runs, to its end or the time limit.
5. The `result` record is written. If that fails the reply says `result=not-recorded` and the broker stops changing state.

A crash after step 2 leaves a `reserve` with no `result`. The attempt stays spent, and the request is void after the restart. For `request`, the request file is written first and the `request` record second; a crash between leaves a file the broker does not know, which cannot be approved.

## Rules
Each rule can be tested. "Test" names the test in `prototype/broker/tests/broker.rs` that covers it, where there is one.

1. **An attempt is never given back.** `left` falls only at a `reserve` record and rises only when an approval sets it. A failed worker, a timeout, a worker that did not start, a `worker-changed` at step 3, and a `reserve` with no `result` all leave it spent. Enforced: `Tables::apply`, `Broker::reserve`. Tests: `a_failing_worker_still_costs_the_attempt`, `a_worker_that_times_out_still_costs_the_attempt`, `a_reserve_without_a_result_counts_as_used`.
2. **The reserve is on disk before the worker starts.** `dispatch` reaches the worker only by returning from `reserve`, and `Journal::append` returns after `sync_all`. If the write fails, nothing runs. Test: `a_reserve_without_a_result_counts_as_used` stops after the reserve and finds the worker never ran.
3. **At most M attempts run for an approval of M.** `reserve` refuses when `left` is 0 (`exhausted`); replay refuses a `reserve` that does not take `left` from `left-1`. Test: `happy_path_approve_fewer_then_exactly_that_many`.
4. **Approvals die with the epoch.** Every start writes `boot` with a higher epoch. `approve`, `dispatch` and `revoke` refuse a request of another epoch with `void-epoch`. The check comes after the signature-replay check in `approve`, so an old used signature answers `replay`. Test: `a_restart_voids_approvals_and_the_same_signature_is_not_accepted_again`.
5. **A signature file is accepted once, for good.** The hash of each accepted signature is in the journal and in the table at every start. A second file with the same bytes is the same signature. Enforced: `approve` and the `approve` branch of `apply` (which makes a journal that accepts one twice fail to start). Test: the same.
6. **An approval text is accepted once**, and a request is approved once (`already-approved`). Given the nonce this adds little; it is kept as a second lock.
7. **An approval is never for more than was asked.** `approve` refuses COUNT above `requested` (`over-count`); replay refuses it too. Test: `approving_more_than_requested_is_refused`.
8. **A signature fits one text.** The text carries instance, epoch, request id and digest, nonce, cell, operation, arguments, both counts, expiry, binding, worker hash and worker directory. Tests: `every_bound_field_changes_the_approval_text` (unit), `a_signature_over_another_count_is_refused`, `a_signature_for_another_request_is_refused`, `a_signature_in_another_namespace_is_refused`, `a_signature_by_a_key_that_is_not_enrolled_is_refused`.
9. **The worker's hash is checked before and after the reserve.** Before: the table's hash and directory must equal the request's, and the file's hash must too; a mismatch is `worker-changed` and costs nothing. After: a mismatch costs the attempt and the worker does not run. Enforced: `Broker::reserve`, `Broker::dispatch`. Tests: `a_worker_changed_after_the_approval_is_refused`, `a_worker_that_does_not_match_the_table_at_the_start_is_caught_at_dispatch`.
10. **Nothing runs on a refusal.** Every refusal comes before the `reserve` record.
11. **A journal that does not verify, or does not replay, stops the broker from starting.** A torn last line is reported separately and is cut off only by `repair`, which a person runs. Tests: `a_tampered_journal_stops_the_broker_from_starting`, `records_that_do_not_follow_stop_the_broker_from_starting`.
12. **A failed journal write stops all change.** `Broker::record` sets `failed`; `request`, `approve`, `reserve` and `revoke` then refuse with `broker-failed` until a restart. The same happens if a record just written does not apply to the tables.
13. **Expiry is the earlier of two clocks.** `expired` is true if the system clock has reached `expires` or the monotonic deadline of the running epoch has passed. A clock set back does not lengthen an approval. Test: `an_expired_approval_is_refused`.
14. **The signers file may not change while the broker runs.** `approve` hashes it again. Test: `the_signers_file_may_not_change_under_a_running_broker`.
15. **The broker reads a signature only from inside the state directory** (`read_signature`). The check is on the path as written. See open question 5.
16. **No word reaches a shell.** The grammar of each argument is closed; the worker is started by absolute path with `Command`, never through `sh`. Test: `unknown_operations_wrong_counts_and_hostile_arguments_are_refused`.
17. **A worker starts with the same surroundings every time.** Arguments: the table's directory if any, then the cell, then the arguments. Environment exactly `PATH=/usr/bin:/bin`. Standard input `/dev/null`. Working directory `/`. A time limit (30 seconds, or `serve --timeout` 1 to 3600). Test: `a_worker_gets_the_cell_then_the_arguments_and_nothing_else`.
18. **Output is capped and cannot forge a reply line.** 64 KiB of each stream, every other byte `?`. Test: `worker_output_is_capped`.
19. **Open requests are bounded** at 256 for the running epoch. Test: `the_number_of_open_requests_is_bounded`.
20. **One broker for one state.** The lock on the journal, the 0700 state directory, and a socket at 0600. Test: `a_second_broker_on_the_same_state_is_refused`.
21. **A client that is slow or silent does not hold the broker beyond 5 seconds.** Test: `a_client_that_sends_nothing_does_not_hold_the_broker_for_long`.
22. **The text the person is shown is the text the broker verifies.** Test: `the_text_the_tool_prints_is_the_text_the_broker_verifies`.

## Other commands of the binary
`serve --state DIR --signers FILE --workers FILE [--timeout S]` runs the broker. After the journal is open and the socket bound it unveils the state directory `rwc`, the signers file `r`, the workers table `r`, `/usr/bin/ssh-keygen` `x`, each worker `rx`, `/bin/sh` `x` and `/dev/null` `rw`, locks the list and pledges `stdio rpath wpath cpath flock unix proc exec`. It does not set execpromises. On any system but OpenBSD it says `NOT confined` and goes on. `approval-text` (above). `check JOURNAL` verifies the chain and prints the record count and the head hash. `repair JOURNAL` cuts an unfinished last record off, under the writer's lock. `sha256 FILE` prints a hash for the workers table.

## What the prototype does not do
Who asks and who approves:
- **No caller identity from the kernel.** CELL is what the caller writes. Anyone who can reach the socket can request, dispatch and revoke for any cell and any id they know. The broker does not read the peer's credentials. Plan 26 and decision BI want the cell label from the kernel (decision S).
- **No separate approval channel.** `approve` arrives on the socket that `request` uses. What stops a requester from approving is that it has no enrolled key. Decision Q wants a broker-only endpoint no cell can reach.
- **No check of the FIDO2 flags.** Nothing requires presence or user verification (decision AJ). Any key type in the signers file is accepted. `ssh-keygen -Y verify` checks the verify-required flag only for a certificate that carries `verify-required`.
- **No trusted display.** The text is read in an ordinary terminal from a file the broker's user can write.
- **Approvals are not tied to a session or a job.** Whoever knows the id can spend the attempts or revoke them.
- **No quorum, no roles, no rate limit on approvals.** One identity, `approver`. No second mechanism (decision BH), no standing policy (BK), no operator operations (finding 20, 21). Changing the signers file or the workers table is editing a file and restarting.
- **No machine identity** in the text (finding 18): the instance is a random number.

State:
- **No TPM anchor** (decision BG). The chain shows a changed, removed or reordered record. It does not show records cut off the end, or the whole file put back from an older image. The epoch rule and the nonce limit the damage: after a restart nothing earlier can be approved or dispatched. What is lost is the evidence and the list of used signatures.
- **The broker's files are ordinary files** (finding 19). Root, or the broker's user, can edit the signers file, the workers table and the journal, or trace the process.
- **The journal only grows,** is read whole at each start, and has no rotation or version check: `format=1` is written and never read. Old request files stay.
- **The approval is kept by hash only.** The journal holds the hash of the signature and of the text, not the signature. Plan 26 says the signature is stored in the audit log.
- **A requester can make the journal grow.** Each valid request and each written refusal is a synced record.
- **`check` on a live journal** takes no lock and can read half a line.
- **Time is the system clock** for the signed expiry. There is no trusted time.

Workers:
- **The hash-to-exec window.** The file is hashed and then started by path. OpenBSD has no `fexecve`.
- **Only the worker file is hashed.** For a script, the interpreter and every program it runs are not covered. Both shipped workers are `sh` scripts.
- **Workers are not confined.** With no execpromises, the child starts with no pledge and an empty unveil list; they run as the broker's user.
- **A timeout kills only the direct child** (`child.kill`). A process it started lives on. If it keeps the pipe open, the broker stops waiting for output after 1 second.
- **Revoke does not stop a running worker,** and is not read while one runs. There is no stop before the commit point (decision BJ).
- **Worker output goes back to the caller.**
- **Eight of ten operations have no worker.** `egress-allow` approves a name, not an address. Only binding by content exists. The shipped workers do not sync the file or directory.
- **One thread.** A dispatch blocks everyone for up to the time limit. No signal handling.

## Open questions
Each option has its pros and cons. The first is recommended. None is decided.

**1. How do workers get a pledge and an unveil list of their own?** Plan 26 step 4 asks for execpromises. On OpenBSD, with none, `execve` drops the pledge and empties the unveil list. With them, the child keeps the broker's locked list (from reading `kern_exec.c`; not run).
1. **Each worker confines itself as its first act,** with the narrowest pledge and unveil for its one operation. For: nothing of the broker's list leaks to workers; works with no execpromises. Against: every worker must be a program we write and review; a script cannot do it.
2. **Set execpromises and add every worker's files to the broker's unveil list.** For: follows plan 26 to the letter. Against: the worker then sees the broker's own files, including the state directory, and could not load `ld.so` unless that is listed too.
3. **A launcher process with no state, started per attempt, unveils for one worker and executes it.** For: broker files out of reach. Against: one more program in the trusted path.

**2. What does binding by content cover for a script?**
1. **Workers are static binaries, or the table lists the whole closure** (interpreter, every tool) and each file is hashed. For: the hash means what BI says. Against: shell workers must be rewritten.
2. **Keep scripts, and hash the interpreter and the tools they call.** For: small change. Against: easy to miss a file.
3. **Bind by path on a filesystem no cell can write** (BI option 2). For: simple. Against: trusts more; a departure under BN.

**3. Who may request, approve, dispatch and revoke?**
1. **Separate sockets by role, and the cell from the kernel.** Cells get a socket for `request`, `status`, `dispatch` and `revoke`, and the broker takes the cell from the peer's label. Approval gets a socket only the approval session can reach. For: meets decision BI and Q. Against: needs the cell label (S) and the approval endpoint; neither exists.
2. **One socket, but `request` returns a secret that `dispatch` and `revoke` need.** For: works today. Against: a copied secret is still a transferable approval, and `approve` still shares the channel.

**4. How does the broker check user presence and verification?** `ssh-keygen -Y verify` cannot require the flag for a plain key.
1. **The broker reads the flags itself,** from the signature blob, and still uses `ssh-keygen` for the signature. For: meets plan 26. Against: a parser in the trusted code that must agree with `ssh-keygen` on the same bytes.
2. **Approval keys are certificates with `verify-required`.** For: `ssh-keygen` checks it. Against: needs a signing key for those certificates and a way to keep it offline.
3. **Verify the signature in our own code.** For: one parser. Against: our own signature code in the trusted path; the prototype has only the standard library.

**5. How does the signature reach the broker?** Today it is a path inside the state directory, so the approver needs write access there.
1. **In the `approve` line,** encoded in one word (base64 of the armored file; an Ed25519 signature is a few hundred bytes, under the 8 KiB line). The broker writes its own copy for `ssh-keygen`. For: the approver needs no access to the state. Against: a larger line limit may be needed for other key types.
2. **A directory the approver owns, read by the broker.** For: small change. Against: the broker reads a file another user can swap; it must copy and hash first, as now.
Also fix whatever option is taken so that the path check follows symbolic links: `read_signature` tests the path as written, and `fs::metadata` follows a link inside the directory to a file outside.

**6. How does the journal change its rules?** Replay uses today's rules, so tightening a grammar or removing an operation can make an old journal fail, and the broker will not start.
1. **A checked format number, rules per version, and a checkpoint record at rotation** that carries the used signature hashes and open requests. For: old journals stay readable; rotation becomes possible. Against: more code to review and model.
2. **Never change a rule; only add kinds.** For: simplest. Against: stops any fix to the grammar.
3. **Start a new journal after a failed replay,** with everything void. For: always starts. Against: tampering and an upgrade look the same.

**7. What may a requester make the broker write?** Each written refusal is a synced record.
1. **Write a refusal once for each request and code, count the rest in memory, and do not sync them.** For: refusals are evidence, not enforcement, so a lost one costs no safety; bounds the growth. Against: the log is not a full account of refused calls.
2. **Keep every refusal synced** (plan 26 step 6). For: full record. Against: a requester can stall the broker and fill the disk.

**8. How are timeouts and revoke made real (decision BJ)?**
1. **Start each worker as its own process-group leader, kill the group at the limit, and read the socket while a worker runs** so `revoke` and `status` are answered. For: closes the leak of descendants and the blind wait. Against: needs `setsid` and `killpg` (an `unsafe` call, in `pukara_common` only) and a second thread or polling, with the journal behind a lock.
2. **Keep one thread and shorten the limit.** For: nothing new. Against: both gaps stay.
Either way a stop before the commit point needs the worker's help; the broker cannot know where it is.

**9. What may a worker return to the cell?**
1. **Only a status and a code from a closed list;** the worker's text goes to the approver's view and the journal. For: no channel from a privileged worker to the requester. Against: harder to debug for the requester.
2. **The capped, filtered text, as now.** For: simple. Against: the channel stays.

**10. What is anchored, and when?** Because approvals die at a restart, a rolled-back journal revives no approval (rule 4). It destroys evidence and the used-signature list.
1. **Anchor the head to the TPM counter when the driver exists; until then, `check` prints the head and a person notes it elsewhere,** and a receiver, if configured, holds a signed receipt (finding 14). For: honest about what is lost. Against: no protection in the alpha.
2. **Let approvals outlive a restart once anchored** (decision BG option 2). For: no lost attempts. Against: depends on the anchor and on the nonce rules being modelled first (decision BT).

## What the design still needs
Listed so that nobody reads them as built: the operator operation class and the standing policy (findings 20, 21); the machine identity and one key for each role (finding 18); the broker's state as a signed object (finding 19); a display that frames agent text (finding 22); the approval paths of decision Q; the two other binding modes of decision BI; the second mechanism of decision BH; the switch of decisions BN and BU; a count for each sensitive effect, not only each launch (plan 26 step 5); and the model of decision BT, which would state the epoch, replay and count rules as properties to check.
