// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Runs one child process the way the broker runs everything: by absolute
//! path, never through a shell, with an environment that holds only what is
//! given here, the working directory `/`, a time limit and a cap on the
//! output that is kept.
//!
//! The working directory is `/` because the broker itself moves there once,
//! at its start (`enter_root`), and a child inherits it. The child does not
//! change directory on its own: under the broker's unveil list chdir(2) to
//! `/` would fail, since it needs read access to the target (sys_chdir in
//! OpenBSD's vfs_syscalls.c) and `/` is not unveiled.
//!
//! Limits of this file, stated so that nobody assumes more. Only the child
//! itself is killed at the time limit: the standard library has no call for
//! a process group, and this crate has no `unsafe`, so a descendant that the
//! child started lives on. The child is found by path at exec, after its
//! file was hashed, so there is a window between the two (OpenBSD has no
//! `fexecve`).

use std::ffi::OsStr;
use std::io::{Read, Write};
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

/// How long, after the child is gone, the broker still waits for the last
/// of its output. A descendant that keeps the pipe open is not waited for.
const DRAIN_GRACE: Duration = Duration::from_secs(1);

/// How a child ended.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Status {
    Exit(i32),
    Signal(i32),
    /// The time limit passed and the child was killed.
    Timeout,
    /// The child never started.
    SpawnFailed,
}

impl Status {
    /// The form written to the journal and to the reply.
    pub fn describe(&self) -> String {
        match self {
            Status::Exit(code) => format!("exit:{code}"),
            Status::Signal(signal) => format!("signal:{signal}"),
            Status::Timeout => "timeout".to_string(),
            Status::SpawnFailed => "spawn-failed".to_string(),
        }
    }
}

/// What a finished child left behind.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Outcome {
    pub status: Status,
    /// At most the cap; what came after it was read and thrown away.
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
    /// Whether output was thrown away, or was not waited for.
    pub truncated: bool,
}

/// Moves this process to `/` for good, so that every child starts there.
/// Call it before the process is confined.
pub fn enter_root() -> std::io::Result<()> {
    std::env::set_current_dir("/")
}

/// Reads `source` to its end, keeping the first `cap` bytes.
fn drain(mut source: impl Read, cap: usize) -> (Vec<u8>, bool) {
    let mut kept = Vec::new();
    let mut truncated = false;
    let mut buffer = [0u8; 4096];
    loop {
        match source.read(&mut buffer) {
            Ok(0) => break,
            Ok(n) => {
                let take = n.min(cap - kept.len());
                kept.extend_from_slice(&buffer[..take]);
                if take < n {
                    truncated = true;
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => break,
        }
    }
    (kept, truncated)
}

/// Runs `program` with `args` and waits for it, for at most `limit`.
///
/// The environment is exactly `env`. Standard input is `input`, or
/// `/dev/null` when there is none. The working directory is the caller's,
/// which is `/` once `enter_root` was called.
pub fn run(
    program: &Path,
    args: &[&OsStr],
    env: &[(&str, &str)],
    input: Option<Vec<u8>>,
    limit: Duration,
    cap: usize,
) -> Outcome {
    let failed = |status| Outcome { status, stdout: Vec::new(), stderr: Vec::new(), truncated: false };
    let mut command = Command::new(program);
    command.args(args).env_clear();
    for (key, value) in env {
        command.env(key, value);
    }
    command.stdin(if input.is_some() { Stdio::piped() } else { Stdio::null() });
    command.stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child = match command.spawn() {
        Ok(child) => child,
        Err(_) => return failed(Status::SpawnFailed),
    };

    // Each pipe has a thread of its own, so a child that fills one pipe
    // while the broker reads the other cannot stall both.
    if let (Some(mut stdin), Some(bytes)) = (child.stdin.take(), input) {
        thread::spawn(move || {
            let _ = stdin.write_all(&bytes);
        });
    }
    let (out_tx, out_rx) = mpsc::channel();
    let (err_tx, err_rx) = mpsc::channel();
    if let Some(stdout) = child.stdout.take() {
        thread::spawn(move || {
            let _ = out_tx.send(drain(stdout, cap));
        });
    }
    if let Some(stderr) = child.stderr.take() {
        thread::spawn(move || {
            let _ = err_tx.send(drain(stderr, cap));
        });
    }

    let deadline = Instant::now() + limit;
    let mut pause = Duration::from_millis(1);
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                use std::os::unix::process::ExitStatusExt;
                break match (status.code(), status.signal()) {
                    (Some(code), _) => Status::Exit(code),
                    (None, Some(signal)) => Status::Signal(signal),
                    (None, None) => Status::Signal(0),
                };
            }
            Ok(None) if Instant::now() < deadline => {
                thread::sleep(pause);
                pause = (pause * 2).min(Duration::from_millis(20));
            }
            // The limit passed, or the child cannot be waited for: either
            // way it is killed and the attempt is reported as timed out.
            Ok(None) | Err(_) => {
                let _ = child.kill();
                let _ = child.wait();
                break Status::Timeout;
            }
        }
    };

    let drained = Instant::now() + DRAIN_GRACE;
    let collect = |receiver: mpsc::Receiver<(Vec<u8>, bool)>| {
        let wait = drained.saturating_duration_since(Instant::now());
        receiver.recv_timeout(wait).unwrap_or((Vec::new(), true))
    };
    let (stdout, out_cut) = collect(out_rx);
    let (stderr, err_cut) = collect(err_rx);
    Outcome { status, stdout, stderr, truncated: out_cut || err_cut }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sh(script: &str, limit: Duration, cap: usize) -> Outcome {
        let args = [OsStr::new("-c"), OsStr::new(script)];
        run(Path::new("/bin/sh"), &args, &[("PATH", "/usr/bin:/bin")], None, limit, cap)
    }

    #[test]
    fn exit_status_and_output() {
        let outcome = sh("echo out; echo err >&2; exit 7", Duration::from_secs(10), 1024);
        assert_eq!(outcome.status, Status::Exit(7));
        assert_eq!(outcome.stdout, b"out\n");
        assert_eq!(outcome.stderr, b"err\n");
        assert!(!outcome.truncated);
    }

    #[test]
    fn environment_is_only_what_was_given_and_cwd_is_root() {
        // cargo itself puts CARGO_... variables into the environment of a
        // test, so there is always something that must not come through.
        assert!(std::env::vars_os().any(|(key, _)| key.to_string_lossy().starts_with("CARGO")));
        enter_root().unwrap();
        let outcome = sh("env; pwd", Duration::from_secs(10), 4096);
        let text = String::from_utf8(outcome.stdout).unwrap();
        assert!(text.contains("PATH=/usr/bin:/bin\n"), "{text}");
        assert!(!text.contains("CARGO"), "{text}");
        assert!(!text.contains("HOME="), "{text}");
        assert!(text.lines().any(|line| line == "/"), "{text}");
    }

    #[test]
    fn stdin_is_dev_null_unless_given() {
        let outcome = sh("cat; echo end", Duration::from_secs(10), 1024);
        assert_eq!(outcome.stdout, b"end\n");
        let args = [OsStr::new("-c"), OsStr::new("cat")];
        let outcome =
            run(Path::new("/bin/sh"), &args, &[("PATH", "/usr/bin:/bin")], Some(b"given".to_vec()), Duration::from_secs(10), 1024);
        assert_eq!(outcome.stdout, b"given");
    }

    #[test]
    fn time_limit_kills_the_child() {
        let started = Instant::now();
        let outcome = sh("exec sleep 30", Duration::from_millis(300), 1024);
        assert_eq!(outcome.status, Status::Timeout);
        assert!(started.elapsed() < Duration::from_secs(10));
    }

    #[test]
    fn output_beyond_the_cap_is_dropped() {
        let outcome = sh("i=0; while [ $i -lt 2000 ]; do echo 0123456789; i=$((i+1)); done", Duration::from_secs(20), 100);
        assert_eq!(outcome.status, Status::Exit(0));
        assert_eq!(outcome.stdout.len(), 100);
        assert!(outcome.truncated);
    }

    #[test]
    fn a_descendant_that_holds_the_pipe_is_not_waited_for() {
        let started = Instant::now();
        let outcome = sh("sleep 4 & exit 0", Duration::from_secs(20), 1024);
        assert_eq!(outcome.status, Status::Exit(0));
        assert!(outcome.truncated);
        assert!(started.elapsed() < Duration::from_secs(3), "{:?}", started.elapsed());
    }

    #[test]
    fn a_program_that_does_not_exist_does_not_start() {
        let outcome = run(Path::new("/nonexistent/program"), &[], &[], None, Duration::from_secs(1), 16);
        assert_eq!(outcome.status, Status::SpawnFailed);
    }

    #[test]
    fn killed_by_a_signal() {
        let outcome = sh("kill -9 $$", Duration::from_secs(10), 16);
        assert_eq!(outcome.status, Status::Signal(9));
    }
}
