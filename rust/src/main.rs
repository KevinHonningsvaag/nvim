// Long-running helper process for Neovim. Started once per session by
// lua/rust/init.lua and kept alive, so requests don't pay process startup.
//
// Protocol (both directions: an ASCII header line, then exactly <len> raw bytes):
//   request:  "<id> <command> <len>\n" + arguments joined by NUL
//   response: "<id> <ok|err> <len>\n" + payload (error message for "err")
//   partial:  "<id> part <len>\n" + payload, any number before the final response,
//             for commands that stream results (see Request::send_part)
// Each request runs on its own thread, so responses can arrive out of order.
// "cancel" (argument: a request id) asks a running request to stop early; it
// then answers with the error "cancelled".
// The server exits when stdin closes, i.e. when Neovim goes away.
//
// To add a command: write a function in its own module and add it to `dispatch`.

mod file_explorer;
mod search;

use std::collections::HashMap;
use std::ffi::OsStr;
use std::io::{self, BufRead, Read, Write};
use std::os::unix::ffi::OsStrExt;
use std::panic::{self, AssertUnwindSafe};
use std::str::FromStr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread;

fn dispatch(command: &str, request: &Request) -> io::Result<Vec<u8>> {
    match command {
        "ping" => Ok(b"pong".to_vec()),
        "list_dir" => file_explorer::list_dir(request.os_arg(0)?),
        "search" => search::run(request),
        _ => Err(invalid(format!("unknown command: {command}"))),
    }
}

/// State shared by all requests for the lifetime of the server.
pub struct Shared {
    out: Mutex<io::BufWriter<io::Stdout>>,
    running: Mutex<HashMap<u64, Arc<AtomicBool>>>,
    pub search: search::Cache,
}

pub struct Request<'a> {
    id: u64,
    args: &'a [&'a [u8]],
    cancelled: &'a AtomicBool,
    pub shared: &'a Shared,
}

impl<'a> Request<'a> {
    /// Long-running commands should check this regularly and return `cancelled()`.
    pub fn cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Relaxed)
    }

    /// Send results ahead of the final response, e.g. while a search is still running.
    pub fn send_part(&self, payload: &[u8]) {
        if !self.cancelled() {
            write_frame(self.shared, self.id, "part", payload);
        }
    }

    pub fn arg(&self, index: usize) -> io::Result<&'a [u8]> {
        self.args.get(index).copied().ok_or_else(|| invalid(format!("missing argument {}", index + 1)))
    }

    pub fn os_arg(&self, index: usize) -> io::Result<&'a OsStr> {
        Ok(OsStr::from_bytes(self.arg(index)?))
    }

    pub fn str_arg(&self, index: usize) -> io::Result<&'a str> {
        std::str::from_utf8(self.arg(index)?).map_err(|_| invalid(format!("argument {} is not UTF-8", index + 1)))
    }

    pub fn parse_arg<T: FromStr>(&self, index: usize) -> io::Result<T> {
        let value = self.str_arg(index)?;
        value.parse().map_err(|_| invalid(format!("argument {}: cannot parse {value:?}", index + 1)))
    }
}

pub fn invalid(message: String) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidInput, message)
}

pub fn cancelled() -> io::Error {
    io::Error::new(io::ErrorKind::Interrupted, "cancelled")
}

/// A panicking request must not make shared state unusable for the others.
pub fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn write_frame(shared: &Shared, id: u64, status: &str, payload: &[u8]) {
    let mut out = lock(&shared.out);
    // A failed write means Neovim is gone; the main loop exits on stdin EOF.
    let _ = write!(out, "{id} {status} {}\n", payload.len())
        .and_then(|_| out.write_all(payload))
        .and_then(|_| out.flush());
}

fn respond(shared: &Shared, id: u64, result: io::Result<Vec<u8>>) {
    match result {
        Ok(payload) => write_frame(shared, id, "ok", &payload),
        Err(err) => write_frame(shared, id, "err", err.to_string().as_bytes()),
    }
}

fn main() -> io::Result<()> {
    let shared = Arc::new(Shared {
        out: Mutex::new(io::BufWriter::new(io::stdout())),
        running: Mutex::default(),
        search: search::Cache::default(),
    });
    let mut input = io::stdin().lock();
    let mut header = String::new();
    loop {
        header.clear();
        if input.read_line(&mut header)? == 0 {
            return Ok(());
        }
        let mut fields = header.trim_end().splitn(3, ' ');
        let (Some(id), Some(command), Some(len)) = (fields.next(), fields.next(), fields.next()) else {
            return Err(invalid(format!("malformed request header: {header:?}")));
        };
        let id: u64 = id.parse().map_err(|_| invalid(format!("bad id: {id}")))?;
        let len: usize = len.parse().map_err(|_| invalid(format!("bad length: {len}")))?;
        let command = command.to_string();
        let mut body = vec![0; len];
        input.read_exact(&mut body)?;

        if command == "cancel" {
            let target = std::str::from_utf8(&body).ok().and_then(|value| value.parse::<u64>().ok());
            if let Some(flag) = target.and_then(|target| lock(&shared.running).get(&target).cloned()) {
                flag.store(true, Ordering::Relaxed);
            }
            respond(&shared, id, Ok(Vec::new()));
            continue;
        }

        let flag = Arc::new(AtomicBool::new(false));
        lock(&shared.running).insert(id, Arc::clone(&flag));
        let shared = Arc::clone(&shared);
        thread::spawn(move || {
            let args: Vec<&[u8]> = if body.is_empty() { Vec::new() } else { body.split(|b| *b == 0).collect() };
            let request = Request { id, args: &args, cancelled: &flag, shared: &shared };
            // A panicking command answers with an error instead of taking the server down.
            let result = panic::catch_unwind(AssertUnwindSafe(|| dispatch(&command, &request)))
                .unwrap_or_else(|_| Err(io::Error::other(format!("{command} panicked"))));
            lock(&shared.running).remove(&id);
            let result = if flag.load(Ordering::Relaxed) { Err(cancelled()) } else { result };
            respond(&shared, id, result);
        });
    }
}
