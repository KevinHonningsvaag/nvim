//! Search for the picker: fuzzy matching over file and directory paths
//! ([`fuzzy`]) and regex/literal search inside files ([`content`]).
//!
//! The directory walk is cached per (root, show_all, generation) in an
//! [`IndexCache`]. Callers bump the generation to force a fresh walk (Neovim does
//! that each time the picker opens), so typing only re-matches in memory.
//! Like ripgrep, .gitignore files only count inside a git repository.
//!
//! Match ranges are `(start, end)` byte offsets: into the path for fuzzy matches
//! and into the original line for content hits.

use crate::{cancelled, invalid, lock};
use ignore::{WalkBuilder, WalkState};
use nucleo_matcher::pattern::{CaseMatching, Normalization, Pattern};
use nucleo_matcher::{Config, Matcher, Utf32Str};
use regex::bytes::{Regex, RegexBuilder};
use std::collections::BTreeMap;
use std::ffi::OsStr;
use std::fs;
use std::io;
use std::mem;
use std::os::unix::ffi::OsStrExt;
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

const MAX_FILE_SIZE: u64 = 16 * 1024 * 1024;
/// Longest line text kept per content hit.
pub const MAX_TEXT: usize = 300;
/// Safety cap so a search for "e" from / can't fill the caller's memory.
pub const MAX_HITS: usize = 100_000;
/// Content hits are handed over in batches at most this often (the first at once).
const FLUSH_INTERVAL: Duration = Duration::from_millis(50);

pub type Range = (usize, usize);

/// A path relative to the search root.
pub struct Item {
    bytes: Vec<u8>,
    text: String,
    /// `text` is byte-identical to `bytes`, so match ranges can be reported.
    exact: bool,
}

impl Item {
    pub fn new(path: &Path) -> Self {
        let bytes = path.as_os_str().as_bytes().to_vec();
        let text = String::from_utf8_lossy(&bytes).into_owned();
        let exact = text.as_bytes() == bytes.as_slice();
        Item { bytes, text, exact }
    }

    pub fn path(&self) -> &[u8] {
        &self.bytes
    }
}

/// Every file and directory below a root, each list sorted by path.
pub struct Index {
    root: Vec<u8>,
    show_all: bool,
    generation: u64,
    files: Vec<Item>,
    dirs: Vec<Item>,
}

impl Index {
    pub fn files(&self) -> &[Item] {
        &self.files
    }

    pub fn dirs(&self) -> &[Item] {
        &self.dirs
    }
}

#[derive(Default)]
pub struct IndexCache {
    index: Mutex<Option<Arc<Index>>>,
}

impl IndexCache {
    /// The index for `root`, walking it unless the cached one matches.
    /// `show_all` includes hidden and ignored files.
    /// Calls arriving during a walk wait for it and share the result.
    pub fn get(&self, root: &Path, show_all: bool, generation: u64) -> Arc<Index> {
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

pub struct Match<'a> {
    pub path: &'a [u8],
    /// Matched characters as merged byte ranges into `path` (empty for non-UTF-8 paths).
    pub ranges: Vec<Range>,
}

pub struct Matches<'a> {
    /// Number of items that matched (before `limit`).
    pub total: usize,
    /// More matched than were returned.
    pub truncated: bool,
    /// Number of items searched.
    pub searched: usize,
    /// The best matches, best first, at most `limit`.
    pub matches: Vec<Match<'a>>,
}

/// Fuzzy-match `query` against `items`, returning the `limit` best.
/// fzf syntax works too: 'exact ^prefix suffix$ !not. An empty query returns
/// the first `limit` items in order.
pub fn fuzzy<'a>(items: &'a [Item], query: &str, limit: usize, cancel: &AtomicBool) -> io::Result<Matches<'a>> {
    if query.trim().is_empty() {
        return Ok(Matches {
            total: items.len(),
            truncated: items.len() > limit,
            searched: items.len(),
            matches: items.iter().take(limit).map(|item| Match { path: &item.bytes, ranges: Vec::new() }).collect(),
        });
    }

    let pattern = Pattern::parse(query, CaseMatching::Smart, Normalization::Smart);
    let mut matcher = Matcher::new(Config::DEFAULT.match_paths());
    let mut buffer = Vec::new();
    let mut scored: Vec<(u32, usize)> = Vec::new();
    for (i, item) in items.iter().enumerate() {
        if i % 4096 == 0 && cancel.load(Ordering::Relaxed) {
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

    let mut indices = Vec::new();
    let matches = scored
        .into_iter()
        .map(|(_, i)| {
            let item = &items[i];
            indices.clear();
            pattern.indices(Utf32Str::new(&item.text, &mut buffer), &mut matcher, &mut indices);
            indices.sort_unstable();
            indices.dedup();
            let ranges = if item.exact { char_ranges(&item.text, &indices) } else { Vec::new() };
            Match { path: &item.bytes, ranges }
        })
        .collect();
    Ok(Matches { total, truncated: total > limit, searched: items.len(), matches })
}

/// Character indices from the matcher to merged byte ranges.
fn char_ranges(text: &str, indices: &[u32]) -> Vec<Range> {
    let mut ranges: Vec<Range> = Vec::new();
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

/// One matching line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Hit {
    /// 1-based line number.
    pub line: usize,
    /// Leading bytes (indentation) left out of `text`.
    pub skip: usize,
    /// The line without its first `skip` bytes, capped at about MAX_TEXT bytes.
    pub text: Vec<u8>,
    /// Matches as byte ranges into the original line.
    pub ranges: Vec<Range>,
}

/// Content hits handed to the caller: (path relative to root, hit).
pub type Batch<'a> = Vec<(&'a [u8], Hit)>;

pub struct ContentSummary {
    /// Number of hits handed over.
    pub total: usize,
    /// More lines matched than were handed over (MAX_HITS reached).
    pub truncated: bool,
    /// Number of files searched.
    pub searched: usize,
}

/// Files finish out of order on the worker threads. The emitter holds results
/// until every earlier file is done, so hits go out sorted by path.
struct Emitter<'a, 's> {
    files: &'a [Item],
    pending: BTreeMap<usize, Vec<Hit>>,
    next: usize,
    batch: Batch<'a>,
    last_flush: Option<Instant>,
    sent: usize,
    sink: &'s mut (dyn FnMut(Batch<'a>) + Send),
}

impl Emitter<'_, '_> {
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
                self.batch.push((path, hit));
            }
        }
    }

    /// The first hits go out at once; after that, batches at most every FLUSH_INTERVAL.
    fn flush(&mut self, force: bool) {
        if self.batch.is_empty() || !(force || self.last_flush.is_none_or(|t| t.elapsed() >= FLUSH_INTERVAL)) {
            return;
        }
        (self.sink)(mem::take(&mut self.batch));
        self.last_flush = Some(Instant::now());
    }
}

/// Search the contents of `files` (relative to `root`) for `query`, a literal
/// string or, with `regex`, a regular expression. Smart case: case-insensitive
/// unless the query has an uppercase letter. Hits go to `sink` in batches while
/// the search runs, in path order. Binary files and files over 16 MiB are skipped.
pub fn content<'a>(
    files: &'a [Item],
    root: &Path,
    query: &str,
    regex: bool,
    cancel: &AtomicBool,
    sink: &mut (dyn FnMut(Batch<'a>) + Send),
) -> io::Result<ContentSummary> {
    if query.is_empty() {
        return Ok(ContentSummary { total: 0, truncated: false, searched: files.len() });
    }
    let source = if regex { query.to_string() } else { regex::escape(query) };
    let pattern = RegexBuilder::new(&source)
        .case_insensitive(!query.chars().any(char::is_uppercase))
        .build()
        .map_err(|err| invalid(err.to_string()))?;

    let next = AtomicUsize::new(0);
    let found = AtomicUsize::new(0);
    let emitter = Mutex::new(Emitter {
        files, pending: BTreeMap::new(), next: 0, batch: Vec::new(), last_flush: None, sent: 0, sink,
    });
    let threads = thread::available_parallelism().map_or(4, |n| n.get());
    thread::scope(|scope| {
        for _ in 0..threads {
            scope.spawn(|| {
                // Every claimed index is searched and handed to the emitter (even with
                // no hits), so the emitter never waits on a file that is skipped.
                while !cancel.load(Ordering::Relaxed) && found.load(Ordering::Relaxed) < MAX_HITS {
                    let i = next.fetch_add(1, Ordering::Relaxed);
                    let Some(item) = files.get(i) else { break };
                    let hits = search_file(&root.join(OsStr::from_bytes(&item.bytes)), &pattern, MAX_HITS);
                    found.fetch_add(hits.len(), Ordering::Relaxed);
                    let mut emitter = lock(&emitter);
                    emitter.add(i, hits);
                    emitter.flush(false);
                }
            });
        }
    });
    if cancel.load(Ordering::Relaxed) {
        return Err(cancelled());
    }
    let mut emitter = emitter.into_inner().unwrap_or_else(|e| e.into_inner());
    emitter.flush(true);
    let found = found.load(Ordering::Relaxed);
    Ok(ContentSummary {
        total: emitter.sent,
        truncated: found > emitter.sent || found >= MAX_HITS,
        searched: files.len(),
    })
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

fn make_hit(line: usize, raw: &[u8], range: Range) -> Hit {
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

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    fn items(paths: &[&str]) -> Vec<Item> {
        paths.iter().map(|path| Item::new(Path::new(path))).collect()
    }

    fn temp_dir(name: &str) -> PathBuf {
        let root = std::env::temp_dir().join(format!("kevinvim-core-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&root).unwrap();
        root
    }

    #[test]
    fn char_ranges_merge_adjacent_characters() {
        assert_eq!(char_ranges("abcdef", &[0, 1, 2, 4]), vec![(0, 3), (4, 5)]);
        // 'ø' is two bytes in UTF-8.
        assert_eq!(char_ranges("søk", &[1, 2]), vec![(1, 4)]);
    }

    #[test]
    fn fuzzy_ranks_better_and_shorter_matches_first() {
        let items = items(&["src/search.rs", "lua/ui/search.lua", "README.md", "src/main.rs"]);
        let result = fuzzy(&items, "search", 10, &AtomicBool::new(false)).unwrap();
        let paths: Vec<&[u8]> = result.matches.iter().map(|m| m.path).collect();
        assert_eq!(paths, vec![&b"src/search.rs"[..], b"lua/ui/search.lua"]);
        assert_eq!((result.total, result.truncated, result.searched), (2, false, 4));
        assert_eq!(result.matches[0].ranges, vec![(4, 10)]);
    }

    #[test]
    fn fuzzy_respects_limit_and_empty_query() {
        let items = items(&["a", "b", "c"]);
        let result = fuzzy(&items, "", 2, &AtomicBool::new(false)).unwrap();
        assert_eq!(result.matches.len(), 2);
        assert!(result.truncated);
        assert_eq!(result.total, 3);
    }

    #[test]
    fn fuzzy_stops_when_cancelled() {
        let items = items(&["a"]);
        let err = fuzzy(&items, "a", 10, &AtomicBool::new(true)).err().unwrap();
        assert_eq!(err.kind(), io::ErrorKind::Interrupted);
    }

    #[test]
    fn make_hit_strips_indentation_up_to_the_match() {
        let hit = make_hit(3, b"    let x = 1;\r", (8, 9));
        assert_eq!(hit, Hit { line: 3, skip: 4, text: b"let x = 1;".to_vec(), ranges: vec![(8, 9)] });
    }

    #[test]
    fn content_streams_hits_in_path_order() {
        let root = temp_dir("content");
        fs::write(root.join("b.txt"), "nothing\nFoo here\n").unwrap();
        fs::write(root.join("a.txt"), "foo\n  bar foo foo\n").unwrap();
        fs::write(root.join("binary.bin"), b"foo\0").unwrap();
        let files = items(&["a.txt", "b.txt", "binary.bin"]);

        let mut seen = Vec::new();
        let summary = content(&files, &root, "foo", false, &AtomicBool::new(false), &mut |batch| {
            seen.extend(batch.into_iter().map(|(path, hit)| (path.to_vec(), hit.line, hit.ranges)));
        })
        .unwrap();
        fs::remove_dir_all(&root).unwrap();

        assert_eq!(
            seen,
            vec![
                (b"a.txt".to_vec(), 1, vec![(0, 3)]),
                (b"a.txt".to_vec(), 2, vec![(6, 9), (10, 13)]),
                (b"b.txt".to_vec(), 2, vec![(0, 3)]),
            ]
        );
        assert_eq!((summary.total, summary.truncated, summary.searched), (3, false, 3));
    }

    #[test]
    fn content_is_case_sensitive_with_uppercase_query() {
        let root = temp_dir("case");
        fs::write(root.join("a.txt"), "foo\nFoo\n").unwrap();
        let files = items(&["a.txt"]);
        let mut lines = Vec::new();
        content(&files, &root, "Foo", false, &AtomicBool::new(false), &mut |batch| {
            lines.extend(batch.into_iter().map(|(_, hit)| hit.line));
        })
        .unwrap();
        fs::remove_dir_all(&root).unwrap();
        assert_eq!(lines, vec![2]);
    }

    #[test]
    fn index_finds_files_and_dirs_and_is_cached_per_generation() {
        let root = temp_dir("index");
        fs::create_dir_all(root.join("sub")).unwrap();
        fs::write(root.join("sub/file.rs"), "").unwrap();
        fs::write(root.join(".hidden"), "").unwrap();
        let cache = IndexCache::default();

        let index = cache.get(&root, false, 1);
        let files: Vec<&[u8]> = index.files().iter().map(Item::path).collect();
        let dirs: Vec<&[u8]> = index.dirs().iter().map(Item::path).collect();
        assert_eq!(files, vec![&b"sub/file.rs"[..]]);
        assert_eq!(dirs, vec![&b"sub"[..]]);
        assert!(Arc::ptr_eq(&index, &cache.get(&root, false, 1)));
        assert!(!Arc::ptr_eq(&index, &cache.get(&root, false, 2)));
        assert_eq!(cache.get(&root, true, 2).files().len(), 2);
        fs::remove_dir_all(&root).unwrap();
    }
}
