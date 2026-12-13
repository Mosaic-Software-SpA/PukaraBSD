// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Tests of the broker through its library, through the real socket and
//! through the built binary. Every test makes its own directory under the
//! system's temporary directory, its own throwaway Ed25519 key with the real
//! `ssh-keygen`, and removes both when it ends. No network, no root.

use pukara_broker::broker::{self, approval_text_from_state, Approved, Broker, Code, Config, Refusal, StartError};
use pukara_broker::server;
use pukara_common::journal;
use std::fs;
use std::io::{Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

const BINARY: &str = env!("CARGO_BIN_EXE_pukara-broker");

struct Fixture {
    root: PathBuf,
    state: PathBuf,
    signers: PathBuf,
    workers: PathBuf,
    key: PathBuf,
    egress: PathBuf,
    signed: AtomicU32,
    /// How long a worker may run. The workers of these tests are a few
    /// lines of shell, but a busy machine has taken more than a second
    /// over one (2026-12-13, a builder under load: two tests then saw
    /// "timeout" where they wanted "exit:0"). So the limit is long, and
    /// the one test of the limit itself sets a short one.
    worker_timeout: Duration,
}

fn keygen(path: &Path) {
    let status = Command::new("/usr/bin/ssh-keygen")
        .args(["-q", "-t", "ed25519", "-N", "", "-C", "throwaway-test-key", "-f"])
        .arg(path)
        .stdin(Stdio::null())
        .status()
        .expect("ssh-keygen must be installed for these tests");
    assert!(status.success());
}

fn signers_line(public_key: &Path, namespace: &str) -> String {
    let public = fs::read_to_string(public_key).unwrap();
    let mut words = public.split_whitespace();
    let (kind, blob) = (words.next().unwrap(), words.next().unwrap());
    format!("approver namespaces=\"{namespace}\" {kind} {blob}\n")
}

fn script(path: &Path, body: &str) {
    fs::write(path, format!("#!/bin/sh\n{body}\n")).unwrap();
    fs::set_permissions(path, fs::Permissions::from_mode(0o755)).unwrap();
}

impl Fixture {
    fn new(name: &str) -> Fixture {
        let root = std::env::temp_dir().join(format!("pkb-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&root).unwrap();
        // The broker works with real paths only.
        let root = fs::canonicalize(&root).unwrap();
        let key = root.join("key");
        keygen(&key);
        let signers = root.join("signers");
        fs::write(&signers, signers_line(&root.join("key.pub"), broker::NAMESPACE)).unwrap();

        let egress = root.join("egress");
        fs::create_dir(&egress).unwrap();
        let bin = root.join("workers");
        fs::create_dir(&bin).unwrap();
        let shipped = Path::new(env!("CARGO_MANIFEST_DIR")).join("workers");
        for name in ["egress-allow.sh", "egress-deny.sh"] {
            fs::copy(shipped.join(name), bin.join(name)).unwrap();
            fs::set_permissions(bin.join(name), fs::Permissions::from_mode(0o755)).unwrap();
        }
        script(&bin.join("fail.sh"), "echo 'it went wrong' >&2\nexit 3");
        script(&bin.join("slow.sh"), "exec sleep 30");
        // About 100 KiB, more than the cap, in 80 lines: 9000 short lines
        // took longer than the 1 s time limit in the emulated OpenBSD guest.
        script(
            &bin.join("loud.sh"),
            "l=0123456789\nfor i in 1 2 3 4 5 6 7; do l=$l$l; done\ni=0\nwhile [ $i -lt 80 ]; do echo $l; i=$((i+1)); done",
        );
        script(&bin.join("args.sh"), "for a in \"$@\"; do echo \"[$a]\"; done\nenv\npwd");
        let fixture =
            Fixture {
            state: root.join("state"),
            workers: root.join("workers.table"),
            signers,
            key,
            egress,
            root,
            signed: AtomicU32::new(0),
            worker_timeout: Duration::from_secs(120),
        };
        fixture.write_table();
        fixture
    }

    /// Writes the workers table from the worker files as they are now.
    fn write_table(&self) {
        let bin = self.root.join("workers");
        let hash = |name: &str| broker::hash_file(&bin.join(name), u64::MAX).unwrap();
        let egress = self.egress.display();
        let mut table = String::from("# OP SHA256 PATH [DIR]\n");
        table.push_str(&format!("egress-allow {} {} {egress}\n", hash("egress-allow.sh"), bin.join("egress-allow.sh").display()));
        table.push_str(&format!("egress-deny {} {} {egress}\n", hash("egress-deny.sh"), bin.join("egress-deny.sh").display()));
        table.push_str(&format!("snapshot-take {} {}\n", hash("fail.sh"), bin.join("fail.sh").display()));
        table.push_str(&format!("cell-destroy {} {}\n", hash("slow.sh"), bin.join("slow.sh").display()));
        table.push_str(&format!("tool-install {} {}\n", hash("loud.sh"), bin.join("loud.sh").display()));
        table.push_str(&format!("cell-caps {} {}\n", hash("args.sh"), bin.join("args.sh").display()));
        fs::write(&self.workers, table).unwrap();
    }

    fn config(&self) -> Config {
        Config {
            state_dir: self.state.clone(),
            signers: self.signers.clone(),
            workers: self.workers.clone(),
            worker_timeout: self.worker_timeout,
        }
    }

    /// Opens the broker. The tests of this file run as threads of one
    /// process, and each starts children. Between fork and exec such a child
    /// holds a copy of every descriptor of the process, the journal of some
    /// other test included, and with it that journal's lock. So a broker
    /// that was just dropped can look locked for a moment; that is waited
    /// out here. A broker in production has no other thread that forks.
    fn try_open(&self) -> Result<Broker, StartError> {
        let patience = Instant::now() + Duration::from_secs(5);
        loop {
            match Broker::open(self.config()) {
                Err(StartError::Locked) if Instant::now() < patience => thread::sleep(Duration::from_millis(5)),
                other => return other,
            }
        }
    }

    fn open(&self) -> Broker {
        self.try_open().expect("the broker starts")
    }

    /// Signs `text` as a person would, with `ssh-keygen -Y sign`, and gives
    /// the path of the signature file, inside the state directory.
    fn sign_with(&self, text: &str, namespace: &str, key: &Path) -> String {
        let n = self.signed.fetch_add(1, Ordering::SeqCst);
        let file = self.state.join("requests").join(format!("signed-{n}.txt"));
        fs::write(&file, text).unwrap();
        let output = Command::new("/usr/bin/ssh-keygen")
            .args(["-Y", "sign", "-n", namespace, "-f"])
            .arg(key)
            .arg(&file)
            .stdin(Stdio::null())
            .output()
            .unwrap();
        assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
        format!("{}.sig", file.display())
    }

    fn sign(&self, text: &str) -> String {
        self.sign_with(text, broker::NAMESPACE, &self.key)
    }

    /// The whole of a person's part: get the text for `(id, count)` from the
    /// state directory, sign it, hand the signature to the broker.
    fn approve(&self, broker: &mut Broker, id: &str, count: u32) -> Result<Approved, Refusal> {
        let text = approval_text_from_state(&self.state, id, count).expect("approval text");
        broker.approve(id, count, &self.sign(&text))
    }

    fn journal(&self) -> PathBuf {
        self.state.join("journal")
    }

    fn kinds(&self) -> Vec<String> {
        journal::verify(&self.journal()).expect("the journal verifies").into_iter().map(|r| r.kind).collect()
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn code<T: std::fmt::Debug>(result: Result<T, Refusal>) -> Code {
    result.expect_err("this must be refused").code
}

const ALLOW: (&str, &[&str]) = ("egress-allow", &["example.org", "443"]);

#[test]
fn happy_path_approve_fewer_then_exactly_that_many() {
    let fx = Fixture::new("happy");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 5, 600, ALLOW.1).unwrap();
    assert_eq!(fs::read_to_string(&made.file).unwrap(), made.request.canonical());
    assert_eq!(fs::metadata(&made.file).unwrap().permissions().mode() & 0o777, 0o600);
    assert_eq!(code(broker.dispatch(&made.id)), Code::NotApproved);

    let approved = fx.approve(&mut broker, &made.id, 2).unwrap();
    assert_eq!(approved.approved, 2);
    assert!(approved.key.starts_with("SHA256:"), "{}", approved.key);

    let first = broker.dispatch(&made.id).unwrap();
    assert_eq!((first.status.as_str(), first.left), ("exit:0", 1));
    assert_eq!(String::from_utf8_lossy(&first.stdout), "allowed example.org:443 for web1\n");
    assert_eq!(fs::read_to_string(fx.egress.join("web1.allow")).unwrap(), "example.org:443\n");
    let second = broker.dispatch(&made.id).unwrap();
    assert_eq!((second.status.as_str(), second.left), ("exit:0", 0));
    assert!(second.result_recorded);

    assert_eq!(code(broker.dispatch(&made.id)), Code::Exhausted);
    assert_eq!(code(broker.dispatch(&made.id)), Code::Exhausted);
    let status = broker.status(&made.id).unwrap();
    assert_eq!((status.state, status.approved, status.left, status.unfinished), ("exhausted", 2, 0, false));
    assert_eq!(
        fx.kinds(),
        ["init", "boot", "request", "deny", "approve", "reserve", "result", "reserve", "result", "deny", "deny"]
    );
    // No temporary file of the worker and no copy of the signature is left.
    let left_over: Vec<_> = fs::read_dir(&fx.egress).unwrap().map(|e| e.unwrap().file_name()).collect();
    assert_eq!(left_over, ["web1.allow"]);
    assert!(!fx.state.join("verify.sig").exists());
}

#[test]
fn the_deny_worker_takes_the_line_out_again() {
    let fx = Fixture::new("deny");
    let mut broker = fx.open();
    let allow = broker.request("web1", "egress-allow", 1, 600, &["example.org", "443"]).unwrap();
    let other = broker.request("web1", "egress-allow", 1, 600, &["example.net", "80"]).unwrap();
    let deny = broker.request("web1", "egress-deny", 1, 600, &["example.org", "443"]).unwrap();
    for id in [&allow.id, &other.id, &deny.id] {
        fx.approve(&mut broker, id, 1).unwrap();
    }
    assert_eq!(broker.dispatch(&allow.id).unwrap().status, "exit:0");
    assert_eq!(broker.dispatch(&other.id).unwrap().status, "exit:0");
    assert_eq!(fs::read_to_string(fx.egress.join("web1.allow")).unwrap(), "example.org:443\nexample.net:80\n");
    assert_eq!(broker.dispatch(&deny.id).unwrap().status, "exit:0");
    assert_eq!(fs::read_to_string(fx.egress.join("web1.allow")).unwrap(), "example.net:80\n");
}

#[test]
fn a_failing_worker_still_costs_the_attempt() {
    let fx = Fixture::new("fail");
    let mut broker = fx.open();
    let made = broker.request("web1", "snapshot-take", 2, 600, &["nightly"]).unwrap();
    fx.approve(&mut broker, &made.id, 2).unwrap();
    let first = broker.dispatch(&made.id).unwrap();
    assert_eq!((first.status.as_str(), first.left), ("exit:3", 1));
    assert_eq!(String::from_utf8_lossy(&first.stderr), "it went wrong\n");
    let second = broker.dispatch(&made.id).unwrap();
    assert_eq!((second.status.as_str(), second.left), ("exit:3", 0));
    assert_eq!(code(broker.dispatch(&made.id)), Code::Exhausted);
}

#[test]
fn a_worker_that_times_out_still_costs_the_attempt() {
    let mut fx = Fixture::new("timeout");
    fx.worker_timeout = Duration::from_secs(1);
    let mut broker = fx.open();
    let made = broker.request("web1", "cell-destroy", 1, 600, &[]).unwrap();
    fx.approve(&mut broker, &made.id, 1).unwrap();
    let started = Instant::now();
    let done = broker.dispatch(&made.id).unwrap();
    assert_eq!((done.status.as_str(), done.left), ("timeout", 0));
    assert!(started.elapsed() < Duration::from_secs(10), "{:?}", started.elapsed());
    assert_eq!(code(broker.dispatch(&made.id)), Code::Exhausted);
    let records = journal::verify(&fx.journal()).unwrap();
    let result = records.iter().find(|r| r.kind == "result").unwrap();
    assert_eq!(result.get("status"), Some("timeout"));
}

#[test]
fn a_worker_gets_the_cell_then_the_arguments_and_nothing_else() {
    let fx = Fixture::new("args");
    let mut broker = fx.open();
    let made = broker.request("build-7", "cell-caps", 1, 600, &["512", "64", "50"]).unwrap();
    fx.approve(&mut broker, &made.id, 1).unwrap();
    let done = broker.dispatch(&made.id).unwrap();
    assert_eq!(done.status, "exit:0");
    let out = String::from_utf8(done.stdout).unwrap();
    assert!(out.starts_with("[build-7]\n[512]\n[64]\n[50]\n"), "{out}");
    assert!(out.contains("PATH=/usr/bin:/bin\n"), "{out}");
    assert!(!out.contains("CARGO") && !out.contains("HOME="), "the environment leaked: {out}");
    assert_eq!(out.lines().last(), Some("/"), "{out}");
}

#[test]
fn worker_output_is_capped() {
    let fx = Fixture::new("loud");
    let mut broker = fx.open();
    let made = broker.request("web1", "tool-install", 1, 600, &["curl-8.9.1"]).unwrap();
    fx.approve(&mut broker, &made.id, 1).unwrap();
    let done = broker.dispatch(&made.id).unwrap();
    assert_eq!(done.status, "exit:0");
    assert_eq!(done.stdout.len(), broker::OUTPUT_CAP);
    assert!(done.truncated);
}

#[test]
fn approving_more_than_requested_is_refused() {
    let fx = Fixture::new("over");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    // The tool will not even print a text for 3 ...
    assert!(approval_text_from_state(&fx.state, &made.id, 3).is_err());
    assert!(approval_text_from_state(&fx.state, &made.id, 0).is_err());
    // ... and a person who signs one made by other means gets nowhere.
    let signature = fx.sign(&made.request.approval_text(3));
    assert_eq!(code(broker.approve(&made.id, 3, &signature)), Code::OverCount);
    assert_eq!(code(broker.approve(&made.id, 1001, &signature)), Code::OverCount);
    assert_eq!(code(broker.approve(&made.id, 0, &signature)), Code::BadArgument);
    assert_eq!(code(broker.dispatch(&made.id)), Code::NotApproved);
    // The request is still open for an approval within the count.
    fx.approve(&mut broker, &made.id, 2).unwrap();
}

#[test]
fn a_signature_over_another_count_is_refused() {
    let fx = Fixture::new("count");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 5, 600, ALLOW.1).unwrap();
    let for_two = fx.sign(&approval_text_from_state(&fx.state, &made.id, 2).unwrap());
    assert_eq!(code(broker.approve(&made.id, 3, &for_two)), Code::BadSignature);
    assert_eq!(code(broker.approve(&made.id, 1, &for_two)), Code::BadSignature);
    assert_eq!(code(broker.dispatch(&made.id)), Code::NotApproved);
    // A refused attempt does not burn the signature: it is good for 2.
    assert_eq!(broker.approve(&made.id, 2, &for_two).unwrap().approved, 2);
}

#[test]
fn a_signature_for_another_request_is_refused() {
    let fx = Fixture::new("other");
    let mut broker = fx.open();
    let first = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    // The same words a second time: a different request all the same.
    let second = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    assert_ne!(first.id, second.id);
    assert_ne!(first.request.nonce, second.request.nonce);
    let for_first = fx.sign(&approval_text_from_state(&fx.state, &first.id, 2).unwrap());
    assert_eq!(code(broker.approve(&second.id, 2, &for_first)), Code::BadSignature);
    broker.approve(&first.id, 2, &for_first).unwrap();
    // Accepted once; not again, for either request.
    assert_eq!(code(broker.approve(&second.id, 2, &for_first)), Code::Replay);
    assert_eq!(code(broker.approve(&first.id, 2, &for_first)), Code::Replay);
    let again = fx.sign(&approval_text_from_state(&fx.state, &first.id, 1).unwrap());
    assert_eq!(code(broker.approve(&first.id, 1, &again)), Code::AlreadyApproved);
}

#[test]
fn a_signature_in_another_namespace_is_refused() {
    let fx = Fixture::new("namespace");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    let text = approval_text_from_state(&fx.state, &made.id, 2).unwrap();
    // The right key, the right text, but signed as a git commit would be.
    let as_git = fx.sign_with(&text, "git", &fx.key);
    assert_eq!(code(broker.approve(&made.id, 2, &as_git)), Code::BadSignature);
    let as_file = fx.sign_with(&text, "file", &fx.key);
    assert_eq!(code(broker.approve(&made.id, 2, &as_file)), Code::BadSignature);
    assert_eq!(code(broker.dispatch(&made.id)), Code::NotApproved);
}

#[test]
fn a_signature_by_a_key_that_is_not_enrolled_is_refused() {
    let fx = Fixture::new("stranger");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    let text = approval_text_from_state(&fx.state, &made.id, 2).unwrap();
    let stranger = fx.root.join("stranger");
    keygen(&stranger);
    let signature = fx.sign_with(&text, broker::NAMESPACE, &stranger);
    assert_eq!(code(broker.approve(&made.id, 2, &signature)), Code::BadSignature);
    assert_eq!(code(broker.dispatch(&made.id)), Code::NotApproved);
}

#[test]
fn a_signature_file_that_is_not_a_signature_or_not_in_the_state_directory_is_refused() {
    let fx = Fixture::new("sigfile");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    let junk = fx.state.join("requests").join("junk.sig");
    fs::write(&junk, "not a signature\n").unwrap();
    assert_eq!(code(broker.approve(&made.id, 2, junk.to_str().unwrap())), Code::BadSignature);
    let missing = fx.state.join("requests").join("missing.sig");
    assert_eq!(code(broker.approve(&made.id, 2, missing.to_str().unwrap())), Code::BadSignature);
    let big = fx.state.join("requests").join("big.sig");
    fs::write(&big, vec![b'a'; 17 * 1024]).unwrap();
    assert_eq!(code(broker.approve(&made.id, 2, big.to_str().unwrap())), Code::BadSignature);
    // A good signature, but kept outside the state directory.
    let good = fx.sign(&approval_text_from_state(&fx.state, &made.id, 2).unwrap());
    let outside = fx.root.join("outside.sig");
    fs::copy(&good, &outside).unwrap();
    assert_eq!(code(broker.approve(&made.id, 2, outside.to_str().unwrap())), Code::Malformed);
    let sneaky = format!("{}/requests/../../outside.sig", fx.state.display());
    assert_eq!(code(broker.approve(&made.id, 2, &sneaky)), Code::Malformed);
    for path in ["relative.sig", "/etc/passwd", "", "/dev/zero"] {
        assert_eq!(code(broker.approve(&made.id, 2, path)), Code::Malformed, "{path:?}");
    }
    broker.approve(&made.id, 2, &good).unwrap();
}

#[test]
fn an_expired_approval_is_refused() {
    // A lifetime is counted in whole seconds of the clock, so one of `ttl`
    // seconds ends between `ttl - 1` and `ttl` seconds after the request.
    // Before the first use below a key signs and the broker checks the
    // signature, each a new process. On a busy builder that alone has taken
    // longer than a lifetime of 2 s, and the test failed on a refusal that
    // was right (seen three times, never on a quiet machine). So: 2 s first,
    // and a longer lifetime only when the machine took the shorter one up.
    // A refusal that comes before the lifetime can have ended still fails.
    for ttl in [2u64, 8, 30] {
        let fx = Fixture::new(&format!("expired-{ttl}"));
        let mut broker = fx.open();
        let started = Instant::now();
        let approved = broker.request("web1", ALLOW.0, 3, ttl, ALLOW.1).unwrap();
        let never = broker.request("web1", ALLOW.0, 3, ttl - 1, ALLOW.1).unwrap();
        let first = match fx.approve(&mut broker, &approved.id, 3) {
            Ok(_) => broker.dispatch(&approved.id).map(|done| done.left),
            Err(refusal) => Err(refusal),
        };
        match first {
            Ok(left) => assert_eq!(left, 2),
            Err(refusal) if refusal.code == Code::Expired && started.elapsed() >= Duration::from_secs(ttl - 1) => {
                eprintln!("a lifetime of {ttl} s was over after {:?}, before the first use: trying a longer one", started.elapsed());
                continue;
            }
            Err(refusal) => panic!("refused {:?} after the request, with a lifetime of {ttl} s: {refusal:?}", started.elapsed()),
        }
        let late = fx.sign(&approval_text_from_state(&fx.state, &never.id, 3).unwrap());
        thread::sleep(Duration::from_secs(ttl) + Duration::from_millis(300));
        assert_eq!(code(broker.dispatch(&approved.id)), Code::Expired);
        assert_eq!(code(broker.approve(&never.id, 3, &late)), Code::Expired);
        assert_eq!(broker.status(&approved.id).unwrap().state, "expired");
        // Two attempts were left; expiry does not hand them out.
        assert_eq!(broker.status(&approved.id).unwrap().left, 2);
        return;
    }
    panic!("the machine was too slow for a lifetime of 30 s");
}

#[test]
fn a_revoked_approval_is_refused() {
    let fx = Fixture::new("revoked");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 3, 600, ALLOW.1).unwrap();
    fx.approve(&mut broker, &made.id, 3).unwrap();
    assert_eq!(broker.dispatch(&made.id).unwrap().left, 2);
    broker.revoke(&made.id).unwrap();
    assert_eq!(code(broker.dispatch(&made.id)), Code::Revoked);
    assert_eq!(code(broker.revoke(&made.id)), Code::Revoked);
    assert_eq!(broker.status(&made.id).unwrap().state, "revoked");

    // Revoked before it was ever approved: an approval comes too late.
    let early = broker.request("web1", ALLOW.0, 3, 600, ALLOW.1).unwrap();
    broker.revoke(&early.id).unwrap();
    assert_eq!(code(fx.approve(&mut broker, &early.id, 1)), Code::Revoked);
    assert_eq!(code(broker.revoke("r999-0123456789abcdef")), Code::UnknownRequest);
}

#[test]
fn a_restart_voids_approvals_and_the_same_signature_is_not_accepted_again() {
    let fx = Fixture::new("restart");
    let mut broker = fx.open();
    assert_eq!(broker.epoch(), 1);
    let instance = broker.instance().to_string();
    let used = broker.request("web1", ALLOW.0, 3, 600, ALLOW.1).unwrap();
    let text = approval_text_from_state(&fx.state, &used.id, 3).unwrap();
    let signature = fx.sign(&text);
    broker.approve(&used.id, 3, &signature).unwrap();
    assert_eq!(broker.dispatch(&used.id).unwrap().left, 2);
    // A second request whose signature was made but never handed in.
    let pending = broker.request("web1", ALLOW.0, 1, 600, ALLOW.1).unwrap();
    let unused_signature = fx.sign(&approval_text_from_state(&fx.state, &pending.id, 1).unwrap());
    let head = broker.journal_head();
    drop(broker);

    let mut broker = fx.open();
    assert_eq!(broker.epoch(), 2);
    assert_eq!(broker.instance(), instance, "the instance id is made once");
    assert_ne!(broker.journal_head(), head, "the boot record moved the head");
    journal::verify(&fx.journal()).expect("the journal still verifies");

    // Two attempts were left. They are void.
    let refusal = broker.dispatch(&used.id).unwrap_err();
    assert_eq!(refusal.code, Code::VoidEpoch);
    assert!(refusal.message.contains("epoch 1") && refusal.message.contains("epoch 2"), "{}", refusal.message);
    let status = broker.status(&used.id).unwrap();
    assert_eq!((status.state, status.left), ("void", 2));
    // The signature that was accepted before the restart is known.
    assert_eq!(code(broker.approve(&used.id, 3, &signature)), Code::Replay);
    // A copy of it in another file is the same signature.
    let copy = fx.state.join("requests").join("copy.sig");
    fs::copy(&signature, &copy).unwrap();
    assert_eq!(code(broker.approve(&used.id, 3, copy.to_str().unwrap())), Code::Replay);
    // A signature that was never used does not revive an old request.
    assert_eq!(code(broker.approve(&pending.id, 1, &unused_signature)), Code::VoidEpoch);
    assert_eq!(code(broker.revoke(&pending.id)), Code::VoidEpoch);

    // The same words asked again make a new request, with a new text; the
    // old signature does not fit it.
    let fresh = broker.request("web1", ALLOW.0, 3, 600, ALLOW.1).unwrap();
    assert_ne!(fresh.id, used.id);
    assert_ne!(approval_text_from_state(&fx.state, &fresh.id, 3).unwrap(), text);
    assert_eq!(code(broker.approve(&fresh.id, 3, &signature)), Code::Replay);
    fx.approve(&mut broker, &fresh.id, 3).unwrap();
    assert_eq!(broker.dispatch(&fresh.id).unwrap().left, 2);
    drop(broker);

    // A third start: still nothing from before can be dispatched.
    let mut broker = fx.open();
    assert_eq!(broker.epoch(), 3);
    for id in [&used.id, &pending.id, &fresh.id] {
        assert_eq!(code(broker.dispatch(id)), Code::VoidEpoch);
    }
    journal::verify(&fx.journal()).expect("the journal still verifies");
}

#[test]
fn a_reserve_without_a_result_counts_as_used() {
    let fx = Fixture::new("crash");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 3, 600, ALLOW.1).unwrap();
    fx.approve(&mut broker, &made.id, 2).unwrap();
    // The first half of a dispatch, and then nothing: the worker never
    // ran and no result was written, as when the broker dies in between.
    let reservation = broker.reserve(&made.id).unwrap();
    assert_eq!(reservation.left, 1);
    assert_eq!(reservation.args, [fx.egress.to_str().unwrap(), "web1", "example.org", "443"]);
    assert!(!fx.egress.join("web1.allow").exists());
    assert_eq!(fx.kinds().last().map(String::as_str), Some("reserve"));
    let status = broker.status(&made.id).unwrap();
    assert_eq!((status.left, status.unfinished), (1, true));
    // In the same run one attempt is left, not two.
    assert_eq!(broker.dispatch(&made.id).unwrap().left, 0);
    assert_eq!(code(broker.dispatch(&made.id)), Code::Exhausted);

    // Now for real: reserve, then drop the broker before any result.
    let again = broker.request("web1", ALLOW.0, 3, 600, ALLOW.1).unwrap();
    fx.approve(&mut broker, &again.id, 3).unwrap();
    assert_eq!(broker.reserve(&again.id).unwrap().left, 2);
    drop(broker);

    let mut broker = fx.open();
    let status = broker.status(&again.id).unwrap();
    assert_eq!((status.state, status.approved, status.left, status.unfinished), ("void", 3, 2, true));
    assert_eq!(status.last_status, None);
    assert_eq!(code(broker.dispatch(&again.id)), Code::VoidEpoch);
    assert_eq!(code(broker.reserve(&again.id)), Code::VoidEpoch);
    journal::verify(&fx.journal()).expect("the journal still verifies");
}

#[test]
fn unknown_operations_wrong_counts_and_hostile_arguments_are_refused() {
    let fx = Fixture::new("hostile");
    let mut broker = fx.open();
    let before = fx.kinds().len();
    for operation in ["run", "exec", "sh", "", "egress-allow;id", "EGRESS-ALLOW", "egress-allow\n"] {
        assert_eq!(code(broker.request("web1", operation, 1, 60, &["example.org", "443"])), Code::UnknownOperation, "{operation:?}");
    }
    let wrong_count: [&[&str]; 4] = [&[], &["example.org"], &["example.org", "443", "extra"], &["a"; 9]];
    for args in wrong_count {
        assert_eq!(code(broker.request("web1", "egress-allow", 1, 60, args)), Code::BadArgument, "{args:?}");
    }
    let long = "a".repeat(300);
    let hostile = [
        "exam ple.org",
        "example.org\n",
        "example.org\nrevoke",
        "..",
        "../../etc/passwd",
        "a..b.org",
        "$(x)",
        "`id`",
        "example.org;id",
        "example.org|id",
        "-oProxyCommand=id",
        "exämple.org",
        "example.org\0",
        "example.org\t",
        "*",
        "10.0.0.1",
        "",
        long.as_str(),
    ];
    for bad in hostile {
        assert_eq!(code(broker.request("web1", "egress-allow", 1, 60, &[bad, "443"])), Code::BadArgument, "host {bad:?}");
        assert_eq!(code(broker.request("web1", "egress-allow", 1, 60, &["example.org", bad])), Code::BadArgument, "port {bad:?}");
        assert_eq!(code(broker.request(bad, "egress-allow", 1, 60, &["example.org", "443"])), Code::BadArgument, "cell {bad:?}");
    }
    for (count, ttl) in [(0, 60), (1001, 60), (1, 0), (1, 86_401), (u32::MAX, 60), (1, u64::MAX)] {
        assert_eq!(code(broker.request("web1", "egress-allow", count, ttl, &["example.org", "443"])), Code::BadArgument);
    }
    // None of it reached the journal or the requests directory.
    assert_eq!(fx.kinds().len(), before);
    assert_eq!(fs::read_dir(fx.state.join("requests")).unwrap().count(), 0);
    // The edges that are allowed.
    broker.request("web1", "egress-allow", 1000, 86_400, &["example.org", "65535"]).unwrap();
}

#[test]
fn an_operation_without_a_worker_is_not_available() {
    let fx = Fixture::new("noworker");
    let mut broker = fx.open();
    let refusal = broker.request("web1", "snapshot-restore", 1, 60, &["ab".repeat(32).as_str()]).unwrap_err();
    assert_eq!(refusal.code, Code::NotAvailable);
    assert!(refusal.message.contains("not available in the alpha"), "{}", refusal.message);
    assert_eq!(code(broker.request("web1", "export-bundle", 1, 60, &["ab".repeat(32).as_str()])), Code::NotAvailable);
}

#[test]
fn a_worker_changed_after_the_approval_is_refused() {
    let fx = Fixture::new("changed");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 3, 600, ALLOW.1).unwrap();
    fx.approve(&mut broker, &made.id, 3).unwrap();
    assert_eq!(broker.dispatch(&made.id).unwrap().left, 2);

    let worker = fx.root.join("workers").join("egress-allow.sh");
    let original = fs::read(&worker).unwrap();
    let marker = fx.root.join("ran-the-changed-worker");
    script(&worker, &format!("touch {}", marker.display()));
    assert_eq!(code(broker.dispatch(&made.id)), Code::WorkerChanged);
    assert!(!marker.exists(), "the changed worker ran");
    // Found before an attempt was taken, so none was.
    assert_eq!(broker.status(&made.id).unwrap().left, 2);

    // Even with the table rewritten to the new hash, a restart is needed to
    // read it, and a restart voids the approval: the approval names the old
    // hash for good.
    fx.write_table();
    assert_eq!(code(broker.dispatch(&made.id)), Code::WorkerChanged);
    fs::write(&worker, &original).unwrap();
    fx.write_table();
    assert_eq!(broker.dispatch(&made.id).unwrap().left, 1);

    // A worker that is gone, or replaced by a link, is refused as well.
    fs::remove_file(&worker).unwrap();
    assert_eq!(code(broker.dispatch(&made.id)), Code::WorkerChanged);
    let elsewhere = fx.root.join("elsewhere.sh");
    fs::write(&elsewhere, &original).unwrap();
    fs::set_permissions(&elsewhere, fs::Permissions::from_mode(0o755)).unwrap();
    std::os::unix::fs::symlink(&elsewhere, &worker).unwrap();
    assert_eq!(code(broker.dispatch(&made.id)), Code::WorkerChanged);
    assert_eq!(broker.status(&made.id).unwrap().left, 1);
}

#[test]
fn a_worker_that_does_not_match_the_table_at_the_start_is_caught_at_dispatch() {
    let fx = Fixture::new("mismatch");
    // The table is written, then the worker is edited: the table is stale.
    let worker = fx.root.join("workers").join("egress-allow.sh");
    let marker = fx.root.join("ran-the-changed-worker");
    script(&worker, &format!("touch {}", marker.display()));
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 1, 600, ALLOW.1).unwrap();
    fx.approve(&mut broker, &made.id, 1).unwrap();
    assert_eq!(code(broker.dispatch(&made.id)), Code::WorkerChanged);
    assert!(!marker.exists());
}

#[test]
fn a_tampered_journal_stops_the_broker_from_starting() {
    let fx = Fixture::new("tamper");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    fx.approve(&mut broker, &made.id, 1).unwrap();
    broker.dispatch(&made.id).unwrap();
    drop(broker);
    let good = fs::read_to_string(fx.journal()).unwrap();

    // Give the attempt back by editing the reserve record.
    assert!(good.contains("left=0"));
    fs::write(fx.journal(), good.replace("left=0", "left=1")).unwrap();
    match fx.try_open() {
        Err(StartError::Journal(message)) => {
            assert!(message.contains("does not verify"), "{message}");
            assert!(message.contains("pukara-broker check"), "{message}");
        }
        other => panic!("the broker started on a tampered journal: {:?}", other.err()),
    }

    // Take the approve record out of the middle.
    let without: String = good.lines().filter(|l| !l.contains("\tapprove\t")).map(|l| format!("{l}\n")).collect();
    assert_ne!(without, good);
    fs::write(fx.journal(), without).unwrap();
    assert!(matches!(fx.try_open(), Err(StartError::Journal(_))));

    // Cutting whole records off the END is the one change the chain cannot
    // see (common/journal.rs says so; only an outside anchor of the head
    // could). Here the reserve and the result are cut off, which hands the
    // attempt back on paper. The broker starts, but in a new epoch, where
    // the approval is void with everything else from before.
    let cut: String = good.lines().filter(|l| !l.contains("\treserve\t") && !l.contains("\tresult\t")).map(|l| format!("{l}\n")).collect();
    assert!(good.starts_with(&cut) && cut.len() < good.len());
    fs::write(fx.journal(), cut).unwrap();
    let mut broker = fx.open();
    assert_eq!(broker.status(&made.id).unwrap().left, 1, "the cut is not noticed");
    assert_eq!(code(broker.dispatch(&made.id)), Code::VoidEpoch);
    drop(broker);

    // A last line cut short, as a torn write would leave it.
    fs::write(fx.journal(), &good[..good.len() - 10]).unwrap();
    assert!(matches!(fx.try_open(), Err(StartError::Journal(_))));

    // A chain that verifies but was not written by a broker: a reserve with
    // nothing before it.
    fs::remove_file(fx.journal()).unwrap();
    let (mut forged, _) = journal::Journal::open(&fx.journal()).unwrap();
    forged.append("reserve", &[("id", "r1-0123456789abcdef"), ("left", "5")]).unwrap();
    drop(forged);
    journal::verify(&fx.journal()).expect("the forged chain itself verifies");
    match fx.try_open() {
        Err(StartError::Journal(message)) => assert!(message.contains("does not follow"), "{message}"),
        other => panic!("the broker started on a forged journal: {:?}", other.err()),
    }

    // The untouched journal still opens.
    fs::write(fx.journal(), &good).unwrap();
    let broker = fx.open();
    assert_eq!(broker.epoch(), 2);
}

#[test]
fn records_that_do_not_follow_stop_the_broker_from_starting() {
    // Each of these is a well-formed chain that a broker never writes.
    let forgeries: [&[(&str, &[(&str, &str)])]; 5] = [
        &[("boot", &[("epoch", "1")])],
        &[("init", &[("instance", "00112233445566778899aabbccddeeff")]), ("boot", &[("epoch", "2")])],
        &[("init", &[("instance", "00112233445566778899aabbccddeeff")]), ("boot", &[("epoch", "1")]), ("mystery", &[])],
        &[
            ("init", &[("instance", "00112233445566778899aabbccddeeff")]),
            ("boot", &[("epoch", "1")]),
            ("approve", &[("id", "r3-0123456789abcdef"), ("count", "1"), ("signature-sha256", "x"), ("text-sha256", "y")]),
        ],
        &[("init", &[("instance", "not-hex")])],
    ];
    for (n, forgery) in forgeries.iter().enumerate() {
        let fx = Fixture::new(&format!("forged{n}"));
        fs::create_dir(&fx.state).unwrap();
        fs::set_permissions(&fx.state, fs::Permissions::from_mode(0o700)).unwrap();
        let (mut forged, _) = journal::Journal::open(&fx.journal()).unwrap();
        for (kind, fields) in forgery.iter() {
            forged.append(kind, fields).unwrap();
        }
        drop(forged);
        assert!(matches!(fx.try_open(), Err(StartError::Journal(_))), "forgery {n} was accepted");
    }
}

#[test]
fn a_second_broker_on_the_same_state_is_refused() {
    let fx = Fixture::new("second");
    let _first = fx.open();
    assert!(matches!(Broker::open(fx.config()), Err(StartError::Locked)));
}

#[test]
fn bad_configuration_stops_the_broker_from_starting() {
    let fx = Fixture::new("config");
    // A state directory that others can reach into.
    fs::create_dir(&fx.state).unwrap();
    fs::set_permissions(&fx.state, fs::Permissions::from_mode(0o755)).unwrap();
    assert!(matches!(fx.try_open(), Err(StartError::Config(_))));
    fs::set_permissions(&fx.state, fs::Permissions::from_mode(0o700)).unwrap();

    // An empty signers file: nobody could approve.
    let signers = fs::read(&fx.signers).unwrap();
    fs::write(&fx.signers, "").unwrap();
    assert!(matches!(fx.try_open(), Err(StartError::Config(_))));
    fs::write(&fx.signers, &signers).unwrap();

    // A workers table that names something that is not an operation, a
    // worker that is not there, a worker reached through a link.
    let table = fs::read_to_string(&fx.workers).unwrap();
    fs::write(&fx.workers, format!("{table}run {} /bin/sh\n", "ab".repeat(32))).unwrap();
    assert!(matches!(fx.try_open(), Err(StartError::Config(_))));
    fs::write(&fx.workers, format!("{table}tool-remove {} {}/workers/none.sh\n", "ab".repeat(32), fx.root.display())).unwrap();
    assert!(matches!(fx.try_open(), Err(StartError::Io(_))));
    let link = fx.root.join("workers").join("link.sh");
    std::os::unix::fs::symlink(fx.root.join("workers").join("fail.sh"), &link).unwrap();
    fs::write(&fx.workers, format!("{table}tool-remove {} {}\n", "ab".repeat(32), link.display())).unwrap();
    assert!(matches!(fx.try_open(), Err(StartError::Config(_))));

    fs::write(&fx.workers, &table).unwrap();
    let broker = fx.open();
    // Nothing above left a boot record behind.
    assert_eq!(broker.epoch(), 1);
}

#[test]
fn the_signers_file_may_not_change_under_a_running_broker() {
    let fx = Fixture::new("signers");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    let text = approval_text_from_state(&fx.state, &made.id, 2).unwrap();
    // Someone enrols a key of their own while the broker runs.
    let stranger = fx.root.join("stranger");
    keygen(&stranger);
    let original = fs::read_to_string(&fx.signers).unwrap();
    fs::write(&fx.signers, format!("{original}{}", signers_line(&fx.root.join("stranger.pub"), broker::NAMESPACE))).unwrap();
    let signature = fx.sign_with(&text, broker::NAMESPACE, &stranger);
    assert_eq!(code(broker.approve(&made.id, 2, &signature)), Code::SignersChanged);
    fs::write(&fx.signers, original).unwrap();
    assert_eq!(code(broker.approve(&made.id, 2, &signature)), Code::BadSignature);
    fx.approve(&mut broker, &made.id, 2).unwrap();
}

#[test]
fn the_number_of_open_requests_is_bounded() {
    let fx = Fixture::new("bound");
    let mut broker = fx.open();
    let mut first = None;
    for _ in 0..broker::MAX_OPEN_REQUESTS {
        let made = broker.request("web1", ALLOW.0, 1, 600, ALLOW.1).unwrap();
        first.get_or_insert(made.id);
    }
    assert_eq!(code(broker.request("web1", ALLOW.0, 1, 600, ALLOW.1)), Code::TooManyOpen);
    broker.revoke(&first.unwrap()).unwrap();
    broker.request("web1", ALLOW.0, 1, 600, ALLOW.1).unwrap();
}

#[test]
fn the_text_the_tool_prints_is_the_text_the_broker_verifies() {
    let fx = Fixture::new("text");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 5, 600, ALLOW.1).unwrap();

    // The built binary, as a person would run it.
    let printed = Command::new(BINARY).args(["approval-text", "--state"]).arg(&fx.state).args([&made.id, "2"]).output().unwrap();
    assert!(printed.status.success(), "{}", String::from_utf8_lossy(&printed.stderr));
    let expected = made.request.approval_text(2);
    assert_eq!(printed.stdout, expected.as_bytes(), "the tool and the broker disagree on the bytes");
    assert_eq!(approval_text_from_state(&fx.state, &made.id, 2).unwrap(), expected);
    for needle in [
        "format: pukara-approval-v1\n".to_string(),
        format!("broker: {}\n", broker.instance()),
        "boot-epoch: 1\n".to_string(),
        format!("request-id: {}\n", made.id),
        "cell: web1\n".to_string(),
        "operation: egress-allow\n".to_string(),
        "arg: example.org\n".to_string(),
        "arg: 443\n".to_string(),
        "requested-count: 5\n".to_string(),
        "approved-count: 2\n".to_string(),
        format!("expires: {}\n", made.request.expires),
        format!("worker-sha256: {}\n", made.request.worker_sha256),
    ] {
        assert!(expected.contains(&needle), "{needle:?} is not in the approval text");
    }

    // Sign exactly the bytes the binary printed; the broker accepts them.
    let signature = fx.sign(std::str::from_utf8(&printed.stdout).unwrap());
    assert_eq!(broker.approve(&made.id, 2, &signature).unwrap().approved, 2);
    let records = journal::verify(&fx.journal()).unwrap();
    let approve = records.iter().find(|r| r.kind == "approve").unwrap();
    let digest = pukara_common::hex(&pukara_common::sha256::digest(&printed.stdout));
    assert_eq!(approve.get("text-sha256"), Some(digest.as_str()));

    // The tool refuses more than was requested, an id that is not one, and
    // a request file that was altered.
    let run = |args: &[&str]| Command::new(BINARY).args(["approval-text", "--state"]).arg(&fx.state).args(args).output().unwrap();
    assert!(!run(&[&made.id, "6"]).status.success());
    assert!(!run(&[&made.id, "0"]).status.success());
    assert!(!run(&["../../etc/passwd", "1"]).status.success());
    let other = broker.request("web1", ALLOW.0, 5, 600, ALLOW.1).unwrap();
    let altered = fs::read_to_string(&other.file).unwrap().replace("arg: 443", "arg: 22");
    fs::write(&other.file, altered).unwrap();
    assert!(!run(&[&other.id, "1"]).status.success(), "an altered request file was accepted by the tool");
    // And if a person signed a text made from an altered file by other
    // means, the broker, which reads the journal, does not accept it.
    let mut forged = other.request.clone();
    forged.args[1] = "22".to_string();
    let signature = fx.sign(&forged.approval_text(1));
    assert_eq!(code(broker.approve(&other.id, 1, &signature)), Code::BadSignature);
}

#[test]
fn the_check_command_verifies_a_journal_and_says_when_it_does_not() {
    let fx = Fixture::new("check");
    let mut broker = fx.open();
    let made = broker.request("web1", ALLOW.0, 2, 600, ALLOW.1).unwrap();
    fx.approve(&mut broker, &made.id, 2).unwrap();
    broker.dispatch(&made.id).unwrap();
    let head = pukara_common::hex(&broker.journal_head());
    drop(broker);

    let check = || Command::new(BINARY).arg("check").arg(fx.journal()).output().unwrap();
    let good = check();
    assert!(good.status.success());
    let printed = String::from_utf8(good.stdout).unwrap();
    assert!(printed.contains("records: 6\n"), "{printed}");
    assert!(printed.contains(&format!("head: {head}\n")), "{printed}");

    let text = fs::read_to_string(fx.journal()).unwrap();
    fs::write(fx.journal(), text.replace("count=2", "count=9")).unwrap();
    let bad = check();
    assert_eq!(bad.status.code(), Some(1));
    let message = String::from_utf8(bad.stderr).unwrap();
    assert!(message.contains("DOES NOT VERIFY") && message.contains("line 3"), "{message}");

    let missing = Command::new(BINARY).arg("check").arg(fx.root.join("no-such-journal")).output().unwrap();
    assert_eq!(missing.status.code(), Some(2));
}

/// A broker that serves its socket on a thread of the test.
struct Served {
    stop: Arc<AtomicBool>,
    thread: Option<thread::JoinHandle<()>>,
    state: PathBuf,
}

impl Served {
    fn start(fx: &Fixture) -> Served {
        let mut broker = fx.open();
        let listener = server::bind(broker.state_dir()).unwrap();
        let stop = Arc::new(AtomicBool::new(false));
        let flag = Arc::clone(&stop);
        let thread = thread::spawn(move || server::serve(&mut broker, &listener, &flag).unwrap());
        Served { stop, thread: Some(thread), state: fx.state.clone() }
    }

    fn send(&self, line: &str) -> String {
        server::client(&self.state, line).unwrap()
    }

    /// Sends raw bytes, closes the sending side, returns the reply.
    fn raw(&self, bytes: &[u8]) -> String {
        let mut stream = UnixStream::connect(server::socket_path(&self.state)).unwrap();
        // The broker may answer and close before everything is written.
        let _ = stream.write_all(bytes);
        let _ = stream.shutdown(std::net::Shutdown::Write);
        // Read by hand: after a refusal the broker closes with part of the
        // input unread, and the reply must survive the error that follows.
        let mut reply = Vec::new();
        let mut buffer = [0u8; 1024];
        while let Ok(n) = stream.read(&mut buffer) {
            if n == 0 {
                break;
            }
            reply.extend_from_slice(&buffer[..n]);
        }
        String::from_utf8(reply).unwrap()
    }
}

impl Drop for Served {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
        // One more connection, so that the loop looks at the flag.
        let _ = UnixStream::connect(server::socket_path(&self.state)).map(|mut s| s.write_all(b"\n"));
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

fn value<'a>(reply: &'a str, key: &str) -> &'a str {
    let first = reply.lines().next().unwrap_or("");
    first
        .split(' ')
        .find_map(|word| word.strip_prefix(key).and_then(|rest| rest.strip_prefix('=')))
        .unwrap_or_else(|| panic!("no {key}= in {first:?}"))
}

#[test]
fn the_whole_path_through_the_real_socket() {
    let fx = Fixture::new("socket");
    let served = Served::start(&fx);
    let socket = server::socket_path(&fx.state);
    assert_eq!(fs::metadata(&socket).unwrap().permissions().mode() & 0o777, 0o600);
    assert_eq!(fs::metadata(&fx.state).unwrap().permissions().mode() & 0o777, 0o700);

    let reply = served.send("request web1 egress-allow 3 600 example.org 443");
    assert!(reply.starts_with("ok id=r"), "{reply}");
    let id = value(&reply, "id").to_string();
    // The reply carries the canonical request, the same bytes as the file.
    let file = value(&reply, "file");
    let body = reply.split_once('\n').unwrap().1;
    assert_eq!(body, fs::read_to_string(file).unwrap());
    assert!(body.starts_with("format: pukara-request-v1\n"));

    assert!(served.send(&format!("status {id}")).contains(" state=requested "));
    assert!(served.send(&format!("dispatch {id}")).starts_with("refused not-approved "));

    let text = approval_text_from_state(&fx.state, &id, 2).unwrap();
    let signature = fx.sign(&text);
    assert!(served.send(&format!("approve {id} 4 {signature}")).starts_with("refused over-count "));
    assert!(served.send(&format!("approve {id} 3 {signature}")).starts_with("refused bad-signature "));
    let reply = served.send(&format!("approve {id} 2 {signature}"));
    assert!(reply.starts_with(&format!("ok id={id} approved=2 left=2 key=SHA256:")), "{reply}");
    assert!(served.send(&format!("approve {id} 2 {signature}")).starts_with("refused replay "));

    let reply = served.send(&format!("dispatch {id}"));
    assert_eq!(reply, format!("ok id={id} status=exit:0 left=1\nout: allowed example.org:443 for web1\n"));
    assert_eq!(value(&served.send(&format!("dispatch {id}")), "left"), "0");
    assert!(served.send(&format!("dispatch {id}")).starts_with("refused exhausted "));
    assert_eq!(fs::read_to_string(fx.egress.join("web1.allow")).unwrap(), "example.org:443\n");
    let status = served.send(&format!("status {id}"));
    assert_eq!(value(&status, "state"), "exhausted");
    assert_eq!(value(&status, "last"), "exit:0");

    let reply = served.send("request web1 egress-allow 1 600 example.net 80");
    let second = value(&reply, "id").to_string();
    assert_eq!(served.send(&format!("revoke {second}")), format!("ok id={second} state=revoked\n"));
    assert!(served.send(&format!("revoke {second}")).starts_with("refused revoked "));

    // A failing worker through the socket: the reply is still "ok", the
    // attempt is gone, and the worker's words cannot pose as reply lines.
    let reply = served.send("request web1 snapshot-take 1 600 nightly");
    let third = value(&reply, "id").to_string();
    let signature = fx.sign(&approval_text_from_state(&fx.state, &third, 1).unwrap());
    assert!(served.send(&format!("approve {third} 1 {signature}")).starts_with("ok "));
    assert_eq!(served.send(&format!("dispatch {third}")), format!("ok id={third} status=exit:3 left=0\nerr: it went wrong\n"));

    drop(served);
    journal::verify(&fx.journal()).expect("the journal verifies");
}

#[test]
fn malformed_lines_are_refused_at_the_socket() {
    let fx = Fixture::new("malformed");
    let served = Served::start(&fx);
    let before = fx.kinds().len();
    let long_line = format!("request web1 egress-allow 1 60 {} 443\n", "a".repeat(9000));
    let cases: Vec<Vec<u8>> = vec![
        b"".to_vec(),
        b"\n".to_vec(),
        b"status".to_vec(),
        b"request web1 egress-allow 1 60 example.org 443".to_vec(),
        b"request web1 egress-allow 1 60 example.org 443\r\n".to_vec(),
        b"request web1 egress-allow 1 60 example.org  443\n".to_vec(),
        b" request web1 egress-allow 1 60 example.org 443\n".to_vec(),
        b"request web1 egress-allow 1 60 example.org 443 \n".to_vec(),
        b"request\tweb1 egress-allow 1 60 example.org 443\n".to_vec(),
        b"request web1 egress-allow 1 60 ex\0ample.org 443\n".to_vec(),
        "request web1 egress-allow 1 60 exämple.org 443\n".as_bytes().to_vec(),
        b"request web1 egress-allow 1 60 \xff\xfe 443\n".to_vec(),
        b"request web1 egress-allow one 60 example.org 443\n".to_vec(),
        b"request web1 egress-allow 01 60 example.org 443\n".to_vec(),
        b"request web1 egress-allow 1 -60 example.org 443\n".to_vec(),
        b"request web1 egress-allow 99999999999 60 example.org 443\n".to_vec(),
        b"request web1 egress-allow 1 60 example.org 443\nrevoke r1-0123456789abcdef\n".to_vec(),
        b"shutdown\n".to_vec(),
        b"run id\n".to_vec(),
        b"dispatch\n".to_vec(),
        b"dispatch a b\n".to_vec(),
        b"dispatch ../../etc/passwd\n".to_vec(),
        b"status r1-0123456789abcdef extra\n".to_vec(),
        b"approve r1-0123456789abcdef x /tmp/sig\n".to_vec(),
        b"REQUEST web1 egress-allow 1 60 example.org 443\n".to_vec(),
        long_line.into_bytes(),
    ];
    for case in &cases {
        let reply = served.raw(case);
        assert!(reply.starts_with("refused malformed "), "{:?} -> {reply:?}", String::from_utf8_lossy(case));
        assert_eq!(reply.lines().count(), 1);
    }
    // Well-formed lines that are refused for what they ask.
    for (line, expected) in [
        ("request web1 run 1 60 id", "refused unknown-operation "),
        ("request web1 egress-allow 1 60 example.org", "refused bad-argument "),
        ("request web1 egress-allow 1 60 $(x) 443", "refused bad-argument "),
        ("request web1 egress-allow 1 60 example.org;id 443", "refused bad-argument "),
        ("request ../web1 egress-allow 1 60 example.org 443", "refused bad-argument "),
        ("request web1 egress-allow 0 60 example.org 443", "refused bad-argument "),
        ("request web1 egress-allow 1 60 a b c d e f g h i j", "refused bad-argument "),
        ("request web1 export-bundle 1 60 abab", "refused bad-argument "),
        ("status r1-0123456789abcdef", "refused unknown-request "),
        ("dispatch r1-0123456789abcdef", "refused unknown-request "),
    ] {
        let reply = served.send(line);
        assert!(reply.starts_with(expected), "{line:?} -> {reply:?}");
    }
    // The broker is still there and nothing of the above was recorded.
    assert_eq!(fx.kinds().len(), before);
    assert!(served.send("request web1 egress-allow 1 60 example.org 443").starts_with("ok id="));
}

#[test]
fn a_client_that_sends_nothing_does_not_hold_the_broker_for_long() {
    let fx = Fixture::new("slow");
    let served = Served::start(&fx);
    let started = Instant::now();
    let mut idle = UnixStream::connect(server::socket_path(&fx.state)).unwrap();
    idle.write_all(b"request web1").unwrap();
    // The broker has one thread: this waits behind the idle client.
    let reply = served.send("status r1-0123456789abcdef");
    assert!(reply.starts_with("refused unknown-request "), "{reply}");
    let waited = started.elapsed();
    assert!(waited >= Duration::from_secs(4) && waited < Duration::from_secs(15), "{waited:?}");
    let mut told = String::new();
    idle.read_to_string(&mut told).unwrap();
    assert!(told.starts_with("refused malformed "), "{told}");
}
