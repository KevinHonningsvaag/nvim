//! KevinVim core: editor logic that knows nothing about the editor using it.
//!
//! Used today by the Neovim sidecar (`kevinvim-sidecar`) and later by the TUI.
//! Functions return typed results; turning them into a wire format or widgets is
//! the caller's job. Long-running functions take a `&AtomicBool` cancel flag and
//! return [`cancelled()`] once it is set.

pub mod fs;
pub mod search;
pub mod treesitter;

use std::io;
use std::sync::{Mutex, MutexGuard, PoisonError};

/// Error for bad input (unknown mode, invalid regex, ...).
pub fn invalid(message: impl Into<String>) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidInput, message.into())
}

/// Error returned by work stopped through its cancel flag.
pub fn cancelled() -> io::Error {
    io::Error::new(io::ErrorKind::Interrupted, "cancelled")
}

/// A thread that panicked while holding a lock must not make shared state unusable.
pub fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}
