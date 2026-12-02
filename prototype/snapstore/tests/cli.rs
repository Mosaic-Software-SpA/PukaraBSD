// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The command line through the built binary, one process per command, as a
//! person or the broker would run it. On OpenBSD each command confines
//! itself with unveil and pledge, so this runs that confinement for real; it
//! cannot run inside the test process, which it would confine as well.

use std::ffi::OsStr;
use std::fs;
use std::path::PathBuf;
use std::process::{Command, Output};

const BINARY: &str = env!("CARGO_BIN_EXE_pukara-snap");

/// A directory of its own below the temporary directory, removed at the end.
struct Bed {
    dir: PathBuf,
}

impl Bed {
    fn new(name: &str) -> Bed {
        let dir = std::env::temp_dir().join(format!("pukara-snap-cli-{}-{}", name, std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join("ws")).unwrap();
        // The store works with real paths only (on some systems /tmp is a link).
        Bed { dir: fs::canonicalize(&dir).unwrap() }
    }
}

impl Drop for Bed {
    fn drop(&mut self) {
        if !std::thread::panicking() {
            let _ = fs::remove_dir_all(&self.dir);
        }
    }
}

fn run(args: &[&OsStr]) -> Output {
    Command::new(BINARY).args(args).output().expect("the binary runs")
}

/// The exit status, which must be a plain exit: a process killed by a
/// signal (on OpenBSD, SIGABRT for a pledge or unveil violation) fails here.
fn status(args: &[&OsStr]) -> i32 {
    let output = run(args);
    output.status.code().unwrap_or_else(|| panic!("{args:?} was killed: {output:?}"))
}

fn confinement_line(output: &Output) -> String {
    let stderr = String::from_utf8_lossy(&output.stderr);
    stderr.lines().find(|line| line.starts_with("pukara-snap: confinement: ")).unwrap_or("").to_string()
}

#[test]
fn the_command_line_runs_end_to_end() {
    let bed = Bed::new("e2e");
    let ws = bed.dir.join("ws");
    fs::write(ws.join("-file"), b"content").unwrap();
    let store = bed.dir.join("store");
    let (s, st, w) = (OsStr::new, store.as_os_str(), ws.as_os_str());

    let took = run(&[s("--store"), st, s("take"), s("a"), w, s("--label")]);
    assert_eq!(took.status.code(), Some(0), "{took:?}");
    let confinement = confinement_line(&took);
    if cfg!(target_os = "openbsd") {
        assert_eq!(confinement, "pukara-snap: confinement: confined", "{took:?}");
    } else {
        assert!(confinement.starts_with("pukara-snap: confinement: NOT confined"), "{took:?}");
    }
    let stdout = String::from_utf8(took.stdout).unwrap();
    let id = stdout.lines().next().and_then(|line| line.strip_prefix("snapshot ")).expect("the id").to_string();
    assert_eq!(id.len(), 64, "{stdout}");

    assert_eq!(status(&[s("--store"), st, s("list"), s("a")]), 0);
    assert_eq!(status(&[s("--store"), st, s("check"), s("a")]), 0);
    assert_eq!(status(&[s("--store"), st, s("verify"), s("a"), s(&id)]), 0);
    let target = bed.dir.join("-target");
    assert_eq!(status(&[s("--store"), st, s("restore"), s("a"), s(&id), target.as_os_str()]), 0);
    assert_eq!(fs::read(target.join("-file")).unwrap(), b"content");

    // Failures are 1, wrong usage is 2.
    assert_eq!(status(&[s("--store"), st, s("restore"), s("a"), s(&id), target.as_os_str()]), 1);
    assert_eq!(status(&[s("--store"), st, s("verify"), s("a"), s(&"0".repeat(64))]), 1);
    assert_eq!(status(&[s("--store"), st, s("list"), s("nobody")]), 1);
    assert_eq!(status(&[s("--store"), st, s("check"), s("nobody")]), 1);
    assert_eq!(status(&[s("--store"), st, s("verify"), s("a"), s("not-an-id")]), 2);
    assert_eq!(status(&[s("--store"), st, s("take"), s("a"), w]), 2);
    assert_eq!(status(&[s("--store"), st, s("take"), s("../a"), w, s("label")]), 2);
    assert_eq!(status(&[s("--store"), st, s("prune"), s("a")]), 2);
    assert_eq!(status(&[s("take"), s("a"), w, s("label")]), 2);
    assert_eq!(status(&[s("--store"), st]), 2);
    assert_eq!(status(&[]), 2);
    assert_eq!(status(&[s("--help")]), 0);
    fs::write(store.join("a/index"), "not a journal\n").unwrap();
    assert_eq!(status(&[s("--store"), st, s("check"), s("a")]), 1);
    assert_eq!(status(&[s("--store"), st, s("list"), s("a")]), 1);
}
