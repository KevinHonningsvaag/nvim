// list_dir <directory>
//
// Response: one type byte ('d' or 'f') and the original filename per
// NUL-terminated entry, directories first, then by name.

use crate::Request;
use std::io;
use std::os::unix::ffi::OsStrExt;
use std::path::Path;

pub fn list_dir(request: &Request) -> io::Result<Vec<u8>> {
    let mut out = Vec::new();
    for entry in kevinvim_core::fs::list_dir(Path::new(request.os_arg(0)?))? {
        out.push(if entry.directory { b'd' } else { b'f' });
        out.extend_from_slice(entry.name.as_bytes());
        out.push(0);
    }
    Ok(out)
}
