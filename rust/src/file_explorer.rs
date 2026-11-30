use std::ffi::OsStr;
use std::fs;
use std::io;
use std::os::unix::ffi::OsStrExt;

/// One type byte ('d' or 'f') and the original filename per NUL-terminated entry,
/// directories first, then by name.
pub fn list_dir(directory: &OsStr) -> io::Result<Vec<u8>> {
    let mut entries = Vec::new();
    for entry in fs::read_dir(directory)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        let directory = kind.is_dir() || (kind.is_symlink() && entry.path().is_dir());
        entries.push((!directory, entry.file_name()));
    }
    entries.sort_unstable();
    let mut out = Vec::new();
    for (file, name) in entries {
        out.push(if file { b'f' } else { b'd' });
        out.extend_from_slice(name.as_bytes());
        out.push(0);
    }
    Ok(out)
}
