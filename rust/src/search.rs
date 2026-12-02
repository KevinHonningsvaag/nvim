// Search for the picker in lua/ui/search.lua.
//
// Request arguments: mode ("files" | "dirs" | "content"), root, show_all ("0" | "1"),
// generation, query, regex ("0" | "1"), limit (best fuzzy matches to return),
// and optionally a path relative to root: content search in only that file.
//
// The directory walk is cached per (root, show_all, generation). Lua bumps the
// generation each time the picker opens, so typing only re-matches in memory
// while a newly opened picker always sees the current files.
// Like ripgrep, .gitignore files only count inside a git repository.
//
// Response: "<total>\0<truncated 0|1>\0<searched>\0" followed by records:
//   files/dirs: "<relative path>\0<ranges>\0"
//   content:    "<relative path>\0<line>\0<skip>\0<text>\0<ranges>\0"
// Content search streams its records as "part" frames in path order while it runs
// (up to MAX_HITS lines), so its final response is only the header.
// Ranges are "start-end,start-end" byte offsets: into the path for files/dirs and
// into the original line for content (`text` is that line with `skip` leading
// bytes removed and capped in length).

use crate::{cancelled, invalid, lock, Request};
use ignore::{WalkBuilder, WalkState};
use nucleo_matcher::pattern::{CaseMatching, Normalization, Pattern};
use nucleo_matcher::{Config, Matcher, Utf32Str};
use regex::bytes::{Regex, RegexBuilder};
use std::collections::BTreeMap;
use std::ffi::OsStr;
use std::fs;
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

const MAX_FILE_SIZE: u64 = 16 * 1024 * 1024;
const MAX_TEXT: usize = 300;
/// Safety cap so a search for "e" from / can't fill Neovim's memory.
const MAX_HITS: usize = 100_000;
const FLUSH_INTERVAL: Duration = Duration::from_millis(50);

struct Item {
    bytes: Vec<u8>,
    text: String,
    /// `text` is byte-identical to `bytes`, so match ranges can be reported.
    exact: bool,
}

impl Item {
    fn new(path: &Path) -> Self {
        let bytes = path.as_os_str().as_bytes().to_vec();
        let text = String::from_utf8_lossy(&bytes).into_owned();
        let exact = text.as_bytes() == bytes.as_slice();
        Item { bytes, text, exact }
    }
}

struct Index {
    root: Vec<u8>,
    show_all: bool,
    generation: u64,
    files: Vec<Item>,
    dirs: Vec<Item>,
}

#[derive(Default)]
pub struct Cache {
    index: Mutex<Option<Arc<Index>>>,
}

impl Cache {
    /// Requests arriving during a walk wait for it and share the result.
    fn get(&self, root: &Path, show_all: bool, generation: u64) -> Arc<Index> {
        let mut slot = lock(&self.index);
        if let Some(index) = slot.as_ref() {
            if index.root == root.as_os_str().as_bytes() && index.show_all == show_all && index.generation == generation {
                return Arc::clone(index);
            }
        }
        let index = Arc::new(walk(root, show_all, generation));
        *slot = Some(Arc::clone(&index));
        index
    }
}

/// Each walker thread collects locally and hands its entries over when it finishes.
struct Collector<'a> {
    files: Vec<Item>,
    dirs: Vec<Item>,
    all_files: &'a Mutex<Vec<Item>>,
    all_dirs: &'a Mutex<Vec<Item>>,
}

impl Drop for Collector<'_> {
    fn drop(&mut self) {
        lock(self.all_files).append(&mut self.files);
        lock(self.all_dirs).append(&mut self.dirs);
    }
}

fn walk(root: &Path, show_all: bool, generation: u64) -> Index {
    let all_files = Mutex::new(Vec::new());
    let all_dirs = Mutex::new(Vec::new());
    let mut builder = WalkBuilder::new(root);
    // Standard filters: hidden files, .gitignore, .ignore, global git excludes.
    builder
        .standard_filters(!show_all)
        .filter_entry(|entry| entry.file_name() != ".git");
    builder.build_parallel().run(|| {
        let mut collector = Collector { files: Vec::new(), dirs: Vec::new(), all_files: &all_files, all_dirs: &all_dirs };
        Box::new(move |result| {
            let Ok(entry) = result else { return WalkState::Continue };
            if entry.depth() == 0 {
                return WalkState::Continue;
            }
            let Ok(relative) = entry.path().strip_prefix(root) else { return WalkState::Continue };
            let directory = entry
                .file_type()
                .is_some_and(|kind| kind.is_dir() || (kind.is_symlink() && entry.path().is_dir()));
            let item = Item::new(relative);
            if directory { collector.dirs.push(item) } else { collector.files.push(item) }
            WalkState::Continue
        })
    });
    let mut files = all_files.into_inner().unwrap_or_else(|e| e.into_inner());
    let mut dirs = all_dirs.into_inner().unwrap_or_else(|e| e.into_inner());
    files.sort_unstable_by(|a, b| a.bytes.cmp(&b.bytes));
    dirs.sort_unstable_by(|a, b| a.bytes.cmp(&b.bytes));
    Index { root: root.as_os_str().as_bytes().to_vec(), show_all, generation, files, dirs }
}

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
        "files" => fuzzy(&index.files, query, limit, request),
        "dirs" => fuzzy(&index.dirs, query, limit, request),
        "content" => content(&index.files, root, query, regex, request),
        _ => Err(invalid(format!("unknown search mode: {mode}"))),
    }
}

fn header(out: &mut Vec<u8>, total: usize, truncated: bool, searched: usize) {
    let _ = write!(out, "{total}\0{}\0{searched}\0", truncated as u8);
}

fn write_ranges(out: &mut Vec<u8>, ranges: &[(usize, usize)]) {
    for (i, (start, end)) in ranges.iter().enumerate() {
        let _ = write!(out, "{}{start}-{end}", if i > 0 { "," } else { "" });
    }
    out.push(0);
}

fn fuzzy(items: &[Item], query: &str, limit: usize, request: &Request) -> io::Result<Vec<u8>> {
    let mut out = Vec::new();
    if query.trim().is_empty() {
        header(&mut out, items.len(), items.len() > limit, items.len());
        for item in items.iter().take(limit) {
            out.extend_from_slice(&item.bytes);
            out.push(0);
            write_ranges(&mut out, &[]);
        }
        return Ok(out);
    }

    // fzf syntax works too: 'exact ^prefix suffix$ !not
    let pattern = Pattern::parse(query, CaseMatching::Smart, Normalization::Smart);
    let mut matcher = Matcher::new(Config::DEFAULT.match_paths());
    let mut buffer = Vec::new();
    let mut scored: Vec<(u32, usize)> = Vec::new();
    for (i, item) in items.iter().enumerate() {
        if i % 4096 == 0 && request.cancelled() {
            return Err(cancelled());
        }
        if let Some(score) = pattern.score(Utf32Str::new(&item.text, &mut buffer), &mut matcher) {
            scored.push((score, i));
        }
    }
    let total = scored.len();
    // Best score first; ties go to the shorter path, then alphabetical order.
    let order = |a: &(u32, usize), b: &(u32, usize)| {
        b.0.cmp(&a.0)
            .then_with(|| items[a.1].bytes.len().cmp(&items[b.1].bytes.len()))
            .then(a.1.cmp(&b.1))
    };
    if scored.len() > limit {
        scored.select_nth_unstable_by(limit, order);
        scored.truncate(limit);
    }
    scored.sort_unstable_by(order);

    header(&mut out, total, total > limit, items.len());
    let mut indices = Vec::new();
    for (_, i) in scored {
        let item = &items[i];
        out.extend_from_slice(&item.bytes);
        out.push(0);
        indices.clear();
        pattern.indices(Utf32Str::new(&item.text, &mut buffer), &mut matcher, &mut indices);
        indices.sort_unstable();
        indices.dedup();
        let ranges = if item.exact { char_ranges(&item.text, &indices) } else { Vec::new() };
        write_ranges(&mut out, &ranges);
    }
    Ok(out)
}

/// Character indices from the matcher to merged byte ranges.
fn char_ranges(text: &str, indices: &[u32]) -> Vec<(usize, usize)> {
    let mut ranges: Vec<(usize, usize)> = Vec::new();
    let mut wanted = indices.iter().map(|&i| i as usize).peekable();
    for (char_index, (byte, ch)) in text.char_indices().enumerate() {
        let Some(&next) = wanted.peek() else { break };
        if next != char_index {
            continue;
        }
        wanted.next();
        let end = byte + ch.len_utf8();
        match ranges.last_mut() {
            Some(last) if last.1 == byte => last.1 = end,
            _ => ranges.push((byte, end)),
        }
    }
    ranges
}

struct Hit {
    line: usize,
    skip: usize,
    text: Vec<u8>,
    ranges: Vec<(usize, usize)>,
}

/// Files finish out of order on the worker threads. The emitter holds results
/// until every earlier file is done, so hits stream out sorted by path.
struct Emitter<'a> {
    files: &'a [Item],
    pending: BTreeMap<usize, Vec<Hit>>,
    next: usize,
    buffer: Vec<u8>,
    last_flush: Option<Instant>,
    sent: usize,
}

impl Emitter<'_> {
    fn add(&mut self, index: usize, hits: Vec<Hit>) {
        self.pending.insert(index, hits);
        while let Some(hits) = self.pending.remove(&self.next) {
            let path = &self.files[self.next].bytes;
            self.next += 1;
            for hit in hits {
                if self.sent == MAX_HITS {
                    break;
                }
                self.sent += 1;
                self.buffer.extend_from_slice(path);
                let _ = write!(self.buffer, "\0{}\0{}\0", hit.line, hit.skip);
                self.buffer.extend_from_slice(&hit.text);
                self.buffer.push(0);
                write_ranges(&mut self.buffer, &hit.ranges);
            }
        }
    }

    /// The first hits go out at once; after that, batches at most every FLUSH_INTERVAL.
    fn flush(&mut self, request: &Request, force: bool) {
        if self.buffer.is_empty() || !(force || self.last_flush.is_none_or(|t| t.elapsed() >= FLUSH_INTERVAL)) {
            return;
        }
        request.send_part(&self.buffer);
        self.buffer.clear();
        self.last_flush = Some(Instant::now());
    }
}

fn content(files: &[Item], root: &Path, query: &str, regex: bool, request: &Request) -> io::Result<Vec<u8>> {
    let mut out = Vec::new();
    if query.is_empty() {
        header(&mut out, 0, false, files.len());
        return Ok(out);
    }
    let source = if regex { query.to_string() } else { regex::escape(query) };
    // Smart case: case-insensitive unless the query has an uppercase letter.
    let pattern = RegexBuilder::new(&source)
        .case_insensitive(!query.chars().any(char::is_uppercase))
        .build()
        .map_err(|err| invalid(err.to_string()))?;

    let next = AtomicUsize::new(0);
    let found = AtomicUsize::new(0);
    let emitter = Mutex::new(Emitter {
        files, pending: BTreeMap::new(), next: 0, buffer: Vec::new(), last_flush: None, sent: 0,
    });
    let threads = thread::available_parallelism().map_or(4, |n| n.get());
    thread::scope(|scope| {
        for _ in 0..threads {
            scope.spawn(|| {
                // Every claimed index is searched and handed to the emitter (even with
                // no hits), so the emitter never waits on a file that is skipped.
                while !request.cancelled() && found.load(Ordering::Relaxed) < MAX_HITS {
                    let i = next.fetch_add(1, Ordering::Relaxed);
                    let Some(item) = files.get(i) else { break };
                    let hits = search_file(&root.join(OsStr::from_bytes(&item.bytes)), &pattern, MAX_HITS);
                    found.fetch_add(hits.len(), Ordering::Relaxed);
                    let mut emitter = lock(&emitter);
                    emitter.add(i, hits);
                    emitter.flush(request, false);
                }
            });
        }
    });
    if request.cancelled() {
        return Err(cancelled());
    }
    let mut emitter = emitter.into_inner().unwrap_or_else(|e| e.into_inner());
    emitter.flush(request, true);
    let found = found.load(Ordering::Relaxed);
    header(&mut out, emitter.sent, found > emitter.sent || found >= MAX_HITS, files.len());
    Ok(out)
}

fn search_file(path: &Path, pattern: &Regex, cap: usize) -> Vec<Hit> {
    let mut hits: Vec<Hit> = Vec::new();
    let Ok(meta) = fs::metadata(path) else { return hits };
    if !meta.is_file() || meta.len() > MAX_FILE_SIZE {
        return hits;
    }
    let Ok(data) = fs::read(path) else { return hits };
    if data[..data.len().min(8192)].contains(&0) {
        return hits; // binary
    }
    // Each byte is scanned a bounded number of times: line boundaries are only
    // looked up when a match lands on a new line, and only within the gap since
    // the previous one. (Scanning from every match made minified files with
    // thousands of matches on one huge line quadratic.)
    let (mut line, mut counted) = (1, 0);
    let mut current: Option<(usize, usize)> = None; // (start, end) of the last hit's line
    for found in pattern.find_iter(&data) {
        let start = found.start();
        if start == found.end() {
            continue;
        }
        if let Some((line_start, line_end)) = current {
            if start < line_end {
                if let Some(hit) = hits.last_mut() {
                    // Only ranges that can show up in the capped `text` are useful.
                    if start - line_start < hit.skip + MAX_TEXT {
                        hit.ranges.push((start - line_start, found.end().min(line_end) - line_start));
                    }
                }
                continue;
            }
        }
        if hits.len() >= cap {
            break;
        }
        line += data[counted..start].iter().filter(|&&b| b == b'\n').count();
        counted = start;
        let from = current.map_or(0, |(_, end)| end);
        let line_start = data[from..start].iter().rposition(|&b| b == b'\n').map_or(from, |p| from + p + 1);
        let line_end = data[start..].iter().position(|&b| b == b'\n').map_or(data.len(), |p| start + p);
        current = Some((line_start, line_end));
        hits.push(make_hit(line, &data[line_start..line_end], (start - line_start, found.end().min(line_end) - line_start)));
    }
    hits
}

fn make_hit(line: usize, raw: &[u8], range: (usize, usize)) -> Hit {
    let raw = raw.strip_suffix(b"\r").unwrap_or(raw);
    let indent = raw.iter().take_while(|b| **b == b' ' || **b == b'\t').count();
    let skip = indent.min(range.0);
    let mut end = raw.len().min(skip + MAX_TEXT);
    // Don't cut a UTF-8 character in half.
    while end < raw.len() && end > skip && raw[end] & 0xC0 == 0x80 {
        end -= 1;
    }
    let text = raw[skip..end].iter().map(|&b| if b == 0 { b' ' } else { b }).collect();
    Hit { line, skip, text, ranges: vec![range] }
}
