// search: the picker in lua/ui/search.lua (engine: kevinvim_core::search).
//
// Request arguments: mode ("files" | "dirs" | "content"), root, show_all ("0" | "1"),
// generation, query, regex ("0" | "1"), limit (best fuzzy matches to return),
// and optionally a path relative to root: content search in only that file.
// Lua bumps the generation each time the picker opens, so a newly opened picker
// sees the current files while typing only re-matches the cached walk.
//
// Response: "<total>\0<truncated 0|1>\0<searched>\0" followed by records:
//   files/dirs: "<relative path>\0<ranges>\0"
//   content:    "<relative path>\0<line>\0<skip>\0<text>\0<ranges>\0"
// Content search streams its records as "part" frames in path order while it runs,
// so its final response is only the header.
// Ranges are "start-end,start-end" byte offsets: into the path for files/dirs and
// into the original line for content (`text` is that line with `skip` leading
// bytes removed and capped in length).

use crate::Request;
use kevinvim_core::search::{self, Item, Range};
use kevinvim_core::{cancelled, invalid};
use std::ffi::OsStr;
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;
use std::path::Path;

pub fn run(request: &Request) -> io::Result<Vec<u8>> {
    let mode = request.str_arg(0)?;
    let root = Path::new(request.os_arg(1)?);
    let show_all = request.str_arg(2)? == "1";
    let generation: u64 = request.parse_arg(3)?;
    let query = request.str_arg(4)?;
    let regex = request.str_arg(5)? == "1";
    let limit: usize = request.parse_arg(6)?;

    if let Some(only) = request.arg(7).ok().filter(|path| !path.is_empty()) {
        if mode != "content" {
            return Err(invalid(format!("a single file can only be searched in content mode, not {mode}")));
        }
        let files = [Item::new(Path::new(OsStr::from_bytes(only)))];
        return content(&files, root, query, regex, request);
    }

    let index = request.shared.search.get(root, show_all, generation);
    if request.cancelled() {
        return Err(cancelled());
    }
    match mode {
        "files" => fuzzy(index.files(), query, limit, request),
        "dirs" => fuzzy(index.dirs(), query, limit, request),
        "content" => content(index.files(), root, query, regex, request),
        _ => Err(invalid(format!("unknown search mode: {mode}"))),
    }
}

fn header(out: &mut Vec<u8>, total: usize, truncated: bool, searched: usize) {
    let _ = write!(out, "{total}\0{}\0{searched}\0", truncated as u8);
}

fn write_ranges(out: &mut Vec<u8>, ranges: &[Range]) {
    for (i, (start, end)) in ranges.iter().enumerate() {
        let _ = write!(out, "{}{start}-{end}", if i > 0 { "," } else { "" });
    }
    out.push(0);
}

fn fuzzy(items: &[Item], query: &str, limit: usize, request: &Request) -> io::Result<Vec<u8>> {
    let result = search::fuzzy(items, query, limit, request.cancel_flag())?;
    let mut out = Vec::new();
    header(&mut out, result.total, result.truncated, result.searched);
    for found in result.matches {
        out.extend_from_slice(found.path);
        out.push(0);
        write_ranges(&mut out, &found.ranges);
    }
    Ok(out)
}

fn content(files: &[Item], root: &Path, query: &str, regex: bool, request: &Request) -> io::Result<Vec<u8>> {
    let mut buffer = Vec::new();
    let summary = search::content(files, root, query, regex, request.cancel_flag(), &mut |batch| {
        buffer.clear();
        for (path, hit) in batch {
            buffer.extend_from_slice(path);
            let _ = write!(buffer, "\0{}\0{}\0", hit.line, hit.skip);
            buffer.extend_from_slice(&hit.text);
            buffer.push(0);
            write_ranges(&mut buffer, &hit.ranges);
        }
        request.send_part(&buffer);
    })?;
    let mut out = Vec::new();
    header(&mut out, summary.total, summary.truncated, summary.searched);
    Ok(out)
}
