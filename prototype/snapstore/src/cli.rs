// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The command line. `main` only calls `run`.

use crate::limits::{Options, CONFINEMENT};
use crate::store::Store;
use crate::{restore, take, Error, Kind};
use pukara_common::{hex, journal, sandbox};
use std::ffi::OsString;
use std::io;
use std::path::Path;

pub const USAGE: &str = "\
pukara-snap: PROTOTYPE of the alpha pass, not to be merged as it is.
A content-addressed chunk store for workspace snapshots. No daemon: each
command runs once and ends.

usage:
  pukara-snap --store DIR take CELL WORKSPACE-DIR LABEL
  pukara-snap --store DIR list CELL
  pukara-snap --store DIR verify CELL SNAPSHOT-ID
  pukara-snap --store DIR restore CELL SNAPSHOT-ID TARGET-DIR
  pukara-snap --store DIR check CELL

take     Stores the tree below WORKSPACE-DIR as a snapshot of CELL and
         prints 'snapshot ID'. Symlinks are stored as symlinks and never
         followed; a fifo, socket or device makes the snapshot fail.
list     Prints the snapshots of CELL, oldest first.
verify   Hashes the manifest of a snapshot and every chunk it names again,
         and checks the chain of the index.
restore  Writes a snapshot into TARGET-DIR, which must not exist or must be
         an empty directory. Nothing that exists is ever overwritten.
check    Verifies the chain of the index of CELL and prints its head.

Each command says on stderr whether it is confined (OpenBSD only).
exit status: 0 success, 1 failure, 2 wrong usage.
";

fn usage_error(message: &str) -> i32 {
    eprintln!("pukara-snap: {message}\n\n{USAGE}");
    2
}

fn failed(error: &Error) -> i32 {
    eprintln!("pukara-snap: {error}");
    if error.kind == Kind::Usage {
        2
    } else {
        1
    }
}

/// Confines the process and says on stderr what came of it. False means
/// confinement exists here and failed: the command must not go on.
fn confine(unveils: &[(&Path, &str)], promises: &str) -> bool {
    let result = (|| {
        for (path, permissions) in unveils {
            let path = path
                .to_str()
                .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "a path to unveil is not UTF-8"))?;
            sandbox::unveil(path, permissions)?;
        }
        sandbox::unveil_lock()?;
        sandbox::pledge(promises, None)
    })();
    eprintln!("pukara-snap: confinement: {}", sandbox::describe(&result));
    result.is_ok()
}

/// Runs one command and returns the exit status.
pub fn run(args: &[OsString]) -> i32 {
    match args.first().and_then(|a| a.to_str()) {
        Some("help") | Some("--help") | Some("-h") => {
            print!("{USAGE}");
            return 0;
        }
        Some("--store") => {}
        _ => return usage_error("the first argument must be --store DIR"),
    }
    let (Some(store_root), Some(command)) = (args.get(1), args.get(2).and_then(|a| a.to_str())) else {
        return usage_error("--store needs DIR, then a command");
    };
    let store_root = Path::new(store_root);
    // Everything behind the command is taken as it is, a leading '-' too.
    let rest = &args[3..];
    let text = |index: usize| rest.get(index).and_then(|a| a.to_str());
    let options = Options::default();

    match (command, rest.len()) {
        ("take", 3) => {
            let (Some(cell), Some(label)) = (text(0), text(2)) else {
                return usage_error("CELL and LABEL must be UTF-8");
            };
            let prepared = match take::prepare(store_root, cell, Path::new(&rest[1]), label, &options) {
                Ok(prepared) => prepared,
                Err(e) => return failed(&e),
            };
            let unveils = [
                (prepared.workspace(), CONFINEMENT.take_unveil_workspace),
                (prepared.store_dir(), CONFINEMENT.take_unveil_store),
            ];
            if !confine(&unveils, CONFINEMENT.take_pledge) {
                return 1;
            }
            match prepared.run() {
                Ok(report) => {
                    println!("snapshot {}", report.id_hex());
                    println!(
                        "files {} dirs {} symlinks {} bytes {} chunks {} new-chunks {} repaired-chunks {}",
                        report.files,
                        report.dirs,
                        report.links,
                        report.bytes,
                        report.chunks,
                        report.new_chunks,
                        report.repaired
                    );
                    0
                }
                Err(e) => failed(&e),
            }
        }
        ("restore", 3) => {
            let (Some(cell), Some(id)) = (text(0), text(1)) else {
                return usage_error("CELL and SNAPSHOT-ID must be UTF-8");
            };
            let prepared = match restore::prepare(store_root, cell, id, Path::new(&rest[2]), &options) {
                Ok(prepared) => prepared,
                Err(e) => return failed(&e),
            };
            let unveils = [
                (prepared.store_dir(), CONFINEMENT.restore_unveil_store),
                (prepared.target(), CONFINEMENT.restore_unveil_target),
            ];
            if !confine(&unveils, CONFINEMENT.restore_pledge) {
                return 1;
            }
            match prepared.run() {
                Ok(report) => {
                    println!(
                        "restored {id}: files {} dirs {} symlinks {} bytes {}",
                        report.files, report.dirs, report.links, report.bytes
                    );
                    0
                }
                Err(e) => failed(&e),
            }
        }
        ("list", 1) | ("check", 1) | ("verify", 2) => {
            let Some(cell) = text(0) else {
                return usage_error("CELL must be UTF-8");
            };
            let store = match Store::locate(store_root, cell) {
                Ok(store) => store,
                Err(e) => return failed(&e),
            };
            if !store.exists() {
                return failed(&Error::new(Kind::NotFound, format!("cell {cell:?} has no snapshots in this store")));
            }
            if !confine(&[(store.dir(), CONFINEMENT.read_unveil_store)], CONFINEMENT.read_pledge) {
                return 1;
            }
            match command {
                "list" => match store.snapshots() {
                    Ok(snapshots) => {
                        for s in snapshots {
                            println!(
                                "{} time={} files={} bytes={} new-chunks={} label={}",
                                hex(&s.id),
                                s.time,
                                s.files,
                                s.bytes,
                                s.new_chunks,
                                journal::escape(&s.label)
                            );
                        }
                        0
                    }
                    Err(e) => failed(&e),
                },
                "check" => match store.index() {
                    Ok((snapshots, head)) => {
                        println!("ok: {} snapshots, head {}", snapshots.len(), hex(&head));
                        0
                    }
                    Err(e) => failed(&e),
                },
                _ => {
                    let Some(id) = text(1) else {
                        return usage_error("SNAPSHOT-ID must be UTF-8");
                    };
                    match restore::verify(store_root, cell, id, &options) {
                        Ok(report) => {
                            println!(
                                "ok: snapshot {id}: files {} dirs {} symlinks {} bytes {}, {} chunks hashed again",
                                report.files, report.dirs, report.links, report.bytes, report.chunks
                            );
                            0
                        }
                        Err(e) => failed(&e),
                    }
                }
            }
        }
        ("take", _) | ("restore", _) | ("list", _) | ("check", _) | ("verify", _) => {
            usage_error(&format!("wrong number of arguments for {command}"))
        }
        _ => usage_error(&format!("unknown command {command:?}")),
    }
}
