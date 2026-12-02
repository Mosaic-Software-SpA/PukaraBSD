// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! The command line. `main` only calls `run`.

use crate::limits::{Limits, CONFINEMENT, MAX_CONNECTIONS, MAX_CONNECTIONS_CEILING};
use crate::proxy::{system_resolver, Config, Proxy};
use crate::tools;
use pukara_common::{hex, journal, sandbox};
use std::io::Write;
use std::net::{SocketAddr, TcpListener};
use std::path::{Path, PathBuf};

pub const USAGE: &str = "\
pukara-egress: PROTOTYPE of the alpha pass, not to be merged as it is.
A default-deny forwarding proxy that is one cell's only way out.

usage:
  pukara-egress serve --listen ADDR:PORT --cell NAME --allow-dir DIR --log FILE
                      [--max-connections N] [--allow-internal]
  pukara-egress check LOGFILE
  pukara-egress probe [--echo TEXT] PROXY-ADDR:PORT HOST:PORT
  pukara-egress echo-server ADDR:PORT

serve        Serves one cell. Accepts only 'CONNECT host:port HTTP/1.1' and
             only for a host:port that is a line of DIR/NAME.allow, which is
             read again for every connection. A missing or malformed list
             allows nothing. Every decision goes to the hash-chained log FILE.
             ADDR must be an address, not a name; port 0 picks a free port.
             Prints 'listening on ADDR:PORT' and whether it is confined.
  --allow-internal
             FOR TESTS ONLY. Does not refuse loopback, private and link-local
             addresses, so that a test can use 127.0.0.1. Never for real use.
check        Verifies the chain of a log and prints the record count and head.
probe        TEST HELPER. Sends one CONNECT through the proxy and prints the
             status line. Exit 0 only on 200 (and, with --echo, only if TEXT
             came back through the tunnel).
echo-server  TEST HELPER, not part of the proxy. Sends every byte back.
             Prints 'listening on ADDR:PORT'.

exit status: 0 success, 1 failure, 2 wrong usage.
";

fn usage_error(message: &str) -> i32 {
    eprintln!("pukara-egress: {message}\n\n{USAGE}");
    2
}

/// Runs one command and returns the exit status.
pub fn run(args: &[String]) -> i32 {
    let Some(command) = args.first() else {
        return usage_error("no command");
    };
    let rest = &args[1..];
    match command.as_str() {
        "serve" => serve(rest),
        "check" => check(rest),
        "probe" => probe(rest),
        "echo-server" => echo_server(rest),
        "help" | "--help" | "-h" => {
            print!("{USAGE}");
            0
        }
        other => usage_error(&format!("unknown command {other:?}")),
    }
}

fn serve(args: &[String]) -> i32 {
    let (mut listen, mut cell, mut allow_dir, mut log) = (None, None, None, None);
    let mut allow_internal = false;
    let mut max_connections = MAX_CONNECTIONS;
    let mut iter = args.iter();
    while let Some(arg) = iter.next() {
        if arg == "--allow-internal" {
            allow_internal = true;
            continue;
        }
        let Some(value) = iter.next() else {
            return usage_error(&format!("{arg} needs a value"));
        };
        match arg.as_str() {
            "--listen" => listen = Some(value.clone()),
            "--cell" => cell = Some(value.clone()),
            "--allow-dir" => allow_dir = Some(PathBuf::from(value)),
            "--log" => log = Some(PathBuf::from(value)),
            "--max-connections" => match value.parse::<usize>() {
                Ok(n) if (1..=MAX_CONNECTIONS_CEILING).contains(&n) => max_connections = n,
                _ => return usage_error(&format!("--max-connections must be from 1 to {MAX_CONNECTIONS_CEILING}")),
            },
            other => return usage_error(&format!("unknown option {other:?}")),
        }
    }
    let (Some(listen), Some(cell), Some(allow_dir), Some(log)) = (listen, cell, allow_dir, log) else {
        return usage_error("serve needs --listen, --cell, --allow-dir and --log");
    };
    let Ok(listen) = listen.parse::<SocketAddr>() else {
        return usage_error("--listen must be ADDR:PORT with a literal address");
    };

    let config = Config {
        cell: cell.clone(),
        allow_dir,
        log,
        allow_internal,
        limits: Limits { max_connections, ..Limits::default() },
        resolver: system_resolver(),
    };
    let proxy = match Proxy::bind(listen, config) {
        Ok(proxy) => proxy,
        Err(e) => {
            eprintln!("pukara-egress: {e}");
            return 1;
        }
    };
    let local = match proxy.local_addr() {
        Ok(local) => local,
        Err(e) => {
            eprintln!("pukara-egress: {e}");
            return 1;
        }
    };

    // Everything that needs a path is open. From here on the process needs
    // the allow-list directory, sockets and the resolver, and nothing else.
    let confined = proxy.confine();
    println!(
        "confinement: {} [unveil {} / pledge {:?}]",
        sandbox::describe(&confined),
        CONFINEMENT.unveil_allow_dir,
        CONFINEMENT.pledge
    );
    if confined.is_err() {
        // Fail closed (decision R): no unconfined fallback where confinement
        // exists and did not work.
        return 1;
    }
    println!("cell {cell}: listening on {local}");
    let _ = std::io::stdout().flush();

    match proxy.run() {
        Ok(()) => 0,
        Err(e) => {
            eprintln!("pukara-egress: {e}");
            1
        }
    }
}

fn check(args: &[String]) -> i32 {
    let [path] = args else {
        return usage_error("check needs exactly one LOGFILE");
    };
    let path = Path::new(path);
    // `journal::verify` reads a missing file as an empty journal. For a
    // check, a log that is not there is a failure.
    if !path.is_file() {
        eprintln!("FAIL: {} is not a file", path.display());
        return 1;
    }
    match journal::verify(path) {
        Ok(records) => {
            let head = records.last().map_or([0u8; 32], |r| r.hash);
            let count = |kind: &str| records.iter().filter(|r| r.kind == kind).count();
            println!("ok: {} records, head {}", records.len(), hex(&head));
            let (allow, deny, fail, close) = (count("allow"), count("deny"), count("fail"), count("close"));
            println!("allow {allow} deny {deny} fail {fail} close {close}");
            0
        }
        Err(e) => {
            eprintln!("FAIL: {e}");
            1
        }
    }
}

fn probe(args: &[String]) -> i32 {
    let (echo, rest) = match args {
        [flag, text, rest @ ..] if flag == "--echo" => (Some(text.as_str()), rest),
        rest => (None, rest),
    };
    let [proxy, target] = rest else {
        return usage_error("probe needs PROXY-ADDR:PORT and HOST:PORT");
    };
    let Ok(proxy) = proxy.parse::<SocketAddr>() else {
        return usage_error("PROXY-ADDR:PORT must be a literal address and a port");
    };
    if target.bytes().any(|b| b.is_ascii_control() || b == b' ') {
        return usage_error("HOST:PORT must not contain spaces or control characters");
    }
    match tools::probe(proxy, target, echo) {
        Ok(answer) => {
            println!("{}", answer.status_line);
            match (answer.status, answer.echoed) {
                (200, None) => 0,
                (200, Some(true)) => {
                    println!("echo: the text came back through the tunnel");
                    0
                }
                (200, Some(false)) => {
                    println!("echo: the text did NOT come back");
                    1
                }
                _ => 1,
            }
        }
        Err(e) => {
            eprintln!("pukara-egress: probe: {e}");
            1
        }
    }
}

fn echo_server(args: &[String]) -> i32 {
    let [listen] = args else {
        return usage_error("echo-server needs exactly one ADDR:PORT");
    };
    let Ok(listen) = listen.parse::<SocketAddr>() else {
        return usage_error("ADDR:PORT must be a literal address and a port");
    };
    let listener = match TcpListener::bind(listen) {
        Ok(listener) => listener,
        Err(e) => {
            eprintln!("pukara-egress: cannot listen on {listen}: {e}");
            return 1;
        }
    };
    match listener.local_addr() {
        Ok(local) => println!("echo-server (test helper): listening on {local}"),
        Err(e) => {
            eprintln!("pukara-egress: {e}");
            return 1;
        }
    }
    let _ = std::io::stdout().flush();
    match tools::echo_serve(listener) {
        Ok(()) => 0,
        Err(e) => {
            eprintln!("pukara-egress: echo-server: {e}");
            1
        }
    }
}
