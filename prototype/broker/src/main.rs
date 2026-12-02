// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The command line of `pukara-broker`. The logic is in the library.

#![forbid(unsafe_code)]

use pukara_broker::broker::{self, Broker, Config};
use pukara_broker::{ops, server};
use pukara_common::{hex, journal, sandbox};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::atomic::AtomicBool;
use std::time::Duration;

const USAGE: &str = "usage:
  pukara-broker serve --state DIR --signers FILE --workers FILE [--timeout SECONDS]
  pukara-broker client --state DIR WORD...
  pukara-broker approval-text --state DIR ID APPROVED-COUNT
  pukara-broker check JOURNAL
  pukara-broker repair JOURNAL
  pukara-broker sha256 FILE";

/// Exit status: 0 done, 1 refused or does not verify, 2 usage or I/O.
const REFUSED: u8 = 1;
const TROUBLE: u8 = 2;

fn usage() -> ExitCode {
    eprintln!("{USAGE}");
    ExitCode::from(TROUBLE)
}

/// Splits `--name value` pairs, each allowed once, from the other words.
fn options(args: &[String], names: &[&str]) -> Option<(Vec<Option<String>>, Vec<String>)> {
    let mut values: Vec<Option<String>> = vec![None; names.len()];
    let mut rest = Vec::new();
    let mut words = args.iter();
    while let Some(word) = words.next() {
        match names.iter().position(|name| name == word) {
            Some(index) if rest.is_empty() => {
                if values[index].is_some() {
                    return None;
                }
                values[index] = Some(words.next()?.clone());
            }
            // After the first plain word everything is a plain word, so a
            // word of a request line is never taken for an option.
            _ => rest.push(word.clone()),
        }
    }
    Some((values, rest))
}

fn serve(args: &[String]) -> ExitCode {
    let Some((values, rest)) = options(args, &["--state", "--signers", "--workers", "--timeout"]) else {
        return usage();
    };
    let [Some(state), Some(signers), Some(workers), timeout] = values.as_slice() else {
        return usage();
    };
    if !rest.is_empty() {
        return usage();
    }
    let worker_timeout = match timeout {
        None => broker::DEFAULT_WORKER_TIMEOUT,
        Some(text) => match ops::canonical_number(text) {
            Some(seconds @ 1..=3600) => Duration::from_secs(seconds),
            _ => {
                eprintln!("pukara-broker: --timeout is 1..=3600 seconds");
                return ExitCode::from(TROUBLE);
            }
        },
    };
    let config = Config {
        state_dir: PathBuf::from(state),
        signers: PathBuf::from(signers),
        workers: PathBuf::from(workers),
        worker_timeout,
    };
    let mut broker = match Broker::open(config) {
        Ok(broker) => broker,
        Err(e) => {
            eprintln!("pukara-broker: not started: {e}");
            return ExitCode::from(REFUSED);
        }
    };
    let listener = match server::bind(broker.state_dir()) {
        Ok(listener) => listener,
        Err(e) => {
            eprintln!("pukara-broker: cannot bind {}: {e}", server::socket_path(broker.state_dir()).display());
            return ExitCode::from(TROUBLE);
        }
    };
    let confined = server::confine(&broker);
    eprintln!("pukara-broker: {}", sandbox::describe(&confined));
    if confined.is_err() {
        // Confinement that was asked for and failed is not skipped.
        return ExitCode::from(TROUBLE);
    }
    eprintln!(
        "pukara-broker: instance {} boot epoch {} journal head {} listening on {}",
        broker.instance(),
        broker.epoch(),
        hex(&broker.journal_head()),
        server::socket_path(broker.state_dir()).display()
    );
    match server::serve(&mut broker, &listener, &AtomicBool::new(false)) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("pukara-broker: {e}");
            ExitCode::from(TROUBLE)
        }
    }
}

fn client(args: &[String]) -> ExitCode {
    let Some((values, words)) = options(args, &["--state"]) else {
        return usage();
    };
    let [Some(state)] = values.as_slice() else {
        return usage();
    };
    if words.is_empty() {
        return usage();
    }
    match server::client(Path::new(state), &words.join(" ")) {
        Ok(reply) => {
            print!("{reply}");
            if reply.starts_with("ok ") {
                ExitCode::SUCCESS
            } else if reply.starts_with("refused ") {
                ExitCode::from(REFUSED)
            } else {
                eprintln!("pukara-broker: the broker closed the connection without a reply");
                ExitCode::from(TROUBLE)
            }
        }
        Err(e) => {
            eprintln!("pukara-broker: {}: {e}", server::socket_path(Path::new(state)).display());
            ExitCode::from(TROUBLE)
        }
    }
}

fn approval_text(args: &[String]) -> ExitCode {
    let Some((values, words)) = options(args, &["--state"]) else {
        return usage();
    };
    let ([Some(state)], [id, approved]) = (values.as_slice(), words.as_slice()) else {
        return usage();
    };
    let Some(approved) = ops::canonical_number(approved).and_then(|n| u32::try_from(n).ok()) else {
        eprintln!("pukara-broker: APPROVED-COUNT is a whole number");
        return ExitCode::from(TROUBLE);
    };
    match broker::approval_text_from_state(Path::new(state), id, approved) {
        Ok(text) => {
            print!("{text}");
            ExitCode::SUCCESS
        }
        Err(why) => {
            eprintln!("pukara-broker: {why}");
            ExitCode::from(REFUSED)
        }
    }
}

/// Cuts an unfinished last record off a journal that a crash left behind.
fn repair(args: &[String]) -> ExitCode {
    let [path] = args else {
        return usage();
    };
    match journal::remove_torn_tail(Path::new(path)) {
        Ok(0) => {
            println!("nothing to repair: the journal verifies as it is");
            ExitCode::SUCCESS
        }
        Ok(bytes) => {
            println!("removed an unfinished record of {bytes} bytes; the journal verifies now");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("pukara-broker: not repaired: {e}");
            ExitCode::from(REFUSED)
        }
    }
}

fn check(args: &[String]) -> ExitCode {
    let [path] = args else {
        return usage();
    };
    let path = Path::new(path);
    if !path.is_file() {
        // A missing file would verify as an empty journal; asking to check
        // a journal that is not there is more likely a wrong path.
        eprintln!("pukara-broker: {} is not a file", path.display());
        return ExitCode::from(TROUBLE);
    }
    match journal::verify(path) {
        Ok(records) => {
            let head = records.last().map_or([0u8; 32], |record| record.hash);
            println!("records: {}", records.len());
            println!("head: {}", hex(&head));
            println!(
                "The chain verifies. It does not show whether records were cut off the end or the whole file was put back \
                 from an older copy: compare the head with one noted elsewhere."
            );
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("pukara-broker: DOES NOT VERIFY: {e}");
            ExitCode::from(REFUSED)
        }
    }
}

fn sha256(args: &[String]) -> ExitCode {
    let [path] = args else {
        return usage();
    };
    match broker::hash_file(Path::new(path), broker::MAX_WORKER_BYTES) {
        Ok(hash) => {
            println!("{hash}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("pukara-broker: {path}: {e}");
            ExitCode::from(TROUBLE)
        }
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = match std::env::args_os().skip(1).map(|a| a.into_string()).collect() {
        Ok(args) => args,
        Err(_) => {
            eprintln!("pukara-broker: arguments must be UTF-8");
            return ExitCode::from(TROUBLE);
        }
    };
    match args.split_first() {
        Some((command, rest)) => match command.as_str() {
            "serve" => serve(rest),
            "client" => client(rest),
            "approval-text" => approval_text(rest),
            "check" => check(rest),
            "repair" => repair(rest),
            "sha256" => sha256(rest),
            _ => usage(),
        },
        None => usage(),
    }
}
