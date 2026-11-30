// One type byte and the original filename per NUL-delimited entry.
use std::env;
use std::fs;
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;

fn main() -> io::Result<()> {
    let directory = env::args_os().nth(1).ok_or(io::ErrorKind::InvalidInput)?;
    let mut entries = Vec::new();
    for entry in fs::read_dir(directory)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        let directory = kind.is_dir() || (kind.is_symlink() && entry.path().is_dir());
        entries.push((!directory, entry.file_name()));
    }
    entries.sort_unstable();
    let mut out = io::BufWriter::new(io::stdout().lock());
    for (file, name) in entries {
        out.write_all(if file { b"f" } else { b"d" })?;
        out.write_all(name.as_bytes())?;
        out.write_all(&[0])?;
    }
    out.flush()
}
