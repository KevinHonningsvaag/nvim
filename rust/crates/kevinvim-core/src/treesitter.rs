//! Installs tree-sitter parsers and their queries into a directory laid out like
//! a Neovim runtime directory:
//!
//! ```text
//! <dest>/parser/<name>.so             compiled grammar
//! <dest>/queries/<name>/*.scm         queries (highlights, injections, folds, ...)
//! <dest>/parser-info/<name>.revision  "<grammar revision>\n<queries revision>\n"
//! ```
//!
//! Both sources are fetched with `git` at a fixed revision (commit or tag). The
//! grammar is compiled with the system C compiler through tree-sitter-loader and
//! loaded once to check its ABI version. Nothing in `dest` changes until every
//! step has succeeded; the revision file is written last and marks a complete
//! install.

use crate::cancelled;
use crate::invalid;
use std::fs;
use std::io;
use std::ops::RangeInclusive;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};
use tree_sitter_loader::{CompileConfig, Loader};

/// A git repository at a fixed revision.
pub struct Source<'a> {
    pub url: &'a str,
    /// Commit hash or tag.
    pub revision: &'a str,
}

pub struct Spec<'a> {
    /// Language name: the file name in `parser/` and the `tree_sitter_<name>` symbol.
    pub name: &'a str,
    pub grammar: Source<'a>,
    /// Directory in the grammar repository that holds `src/` ("" for the root).
    pub location: &'a str,
    pub queries: Source<'a>,
    /// Directory in the queries repository with one subdirectory per language.
    pub queries_path: &'a str,
    /// ABI versions the editor can load.
    pub abi: RangeInclusive<usize>,
}

#[derive(Debug)]
pub struct Installed {
    pub abi: usize,
    /// Query files installed, e.g. "highlights.scm".
    pub queries: Vec<String>,
}

pub fn install(spec: &Spec, dest: &Path, cancel: &AtomicBool) -> io::Result<Installed> {
    validate(spec)?;
    let check = || if cancel.load(Ordering::Relaxed) { Err(cancelled()) } else { Ok(()) };
    let work = WorkDir::new(dest, spec.name)?;

    // Grammar: fetch, compile, load to check that the editor can use it.
    let grammar = work.path.join("grammar");
    fetch(&spec.grammar, &grammar, None)?;
    check()?;
    let src = grammar.join(spec.location).join("src");
    let library = work.path.join(format!("{}.so", spec.name));
    let mut config = CompileConfig::new(&src, None, Some(library.clone()));
    config.name = spec.name.to_string();
    let language = Loader::with_parser_lib_path(work.path.join("lib"))
        .load_language_at_path_with_name(config)
        .map_err(|err| io::Error::other(format!("compiling the {} parser: {err}", spec.name)))?;
    let abi = language.abi_version();
    if !spec.abi.contains(&abi) {
        return Err(invalid(format!(
            "the {} parser has ABI version {abi}, but only {}-{} can be loaded",
            spec.name,
            spec.abi.start(),
            spec.abi.end()
        )));
    }
    check()?;

    // Queries: only the language's own directory is checked out.
    let repository = work.path.join("queries-repo");
    let directory = format!("{}/{}", spec.queries_path.trim_matches('/'), spec.name);
    fetch(&spec.queries, &repository, Some(&directory))?;
    let staged = work.path.join("queries");
    fs::create_dir_all(&staged)?;
    let mut queries = Vec::new();
    if let Ok(entries) = fs::read_dir(repository.join(&directory)) {
        for entry in entries {
            let entry = entry?;
            let name = entry.file_name().to_string_lossy().into_owned();
            if name.ends_with(".scm") && entry.file_type()?.is_file() {
                fs::copy(entry.path(), staged.join(&name))?;
                queries.push(name);
            }
        }
    }
    if queries.is_empty() {
        return Err(invalid(format!("no queries for {} in {}/{directory}", spec.name, spec.queries.url)));
    }
    queries.sort();
    check()?;

    // Install. Renames within `dest` (the work directory lives there too).
    for dir in ["parser", "queries", "parser-info"] {
        fs::create_dir_all(dest.join(dir))?;
    }
    fs::rename(&library, dest.join("parser").join(format!("{}.so", spec.name)))?;
    let target = dest.join("queries").join(spec.name);
    if target.exists() {
        fs::remove_dir_all(&target)?;
    }
    fs::rename(&staged, &target)?;
    let revision = work.path.join("revision");
    fs::write(&revision, format!("{}\n{}\n", spec.grammar.revision, spec.queries.revision))?;
    fs::rename(&revision, dest.join("parser-info").join(format!("{}.revision", spec.name)))?;
    Ok(Installed { abi, queries })
}

/// The values end up in paths, a C symbol name and git arguments.
fn validate(spec: &Spec) -> io::Result<()> {
    let name_ok = !spec.name.is_empty() && spec.name.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_');
    if !name_ok {
        return Err(invalid(format!("invalid language name {:?}", spec.name)));
    }
    for value in [spec.grammar.url, spec.grammar.revision, spec.queries.url, spec.queries.revision] {
        if value.is_empty() || value.starts_with('-') {
            return Err(invalid(format!("invalid source {value:?}")));
        }
    }
    for path in [spec.location, spec.queries_path] {
        if Path::new(path).components().any(|c| !matches!(c, std::path::Component::Normal(_))) {
            return Err(invalid(format!("invalid path {path:?}")));
        }
    }
    Ok(())
}

/// Shallow fetch of one revision. With `only`, just that directory is checked
/// out, and only its files are downloaded (partial clone).
fn fetch(source: &Source, dir: &Path, only: Option<&str>) -> io::Result<()> {
    fs::create_dir_all(dir)?;
    git(dir, &["init", "--quiet"])?;
    git(dir, &["remote", "add", "origin", source.url])?;
    let mut args = vec!["fetch", "--quiet", "--depth", "1"];
    if only.is_some() {
        args.push("--filter=blob:none");
    }
    args.extend(["origin", source.revision]);
    git(dir, &args)?;
    let mut args = vec!["-c", "advice.detachedHead=false", "checkout", "--quiet", "FETCH_HEAD"];
    if let Some(path) = only {
        args.extend(["--", path]);
    }
    git(dir, &args)
}

fn git(dir: &Path, args: &[&str]) -> io::Result<()> {
    let output = Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(args)
        .env("GIT_TERMINAL_PROMPT", "0")
        .stdin(Stdio::null())
        .output()
        .map_err(|err| io::Error::new(err.kind(), format!("running git: {err}")))?;
    if output.status.success() {
        return Ok(());
    }
    let stderr = String::from_utf8_lossy(&output.stderr);
    Err(io::Error::other(format!("git {}: {}", args.join(" "), stderr.trim())))
}

/// Scratch directory inside `dest/.build`, removed when dropped.
struct WorkDir {
    path: PathBuf,
}

impl WorkDir {
    fn new(dest: &Path, name: &str) -> io::Result<Self> {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_nanos());
        let path = dest.join(".build").join(format!("{name}-{}-{nanos}", std::process::id()));
        fs::create_dir_all(&path)?;
        Ok(WorkDir { path })
    }
}

impl Drop for WorkDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn spec<'a>(name: &'a str, revision: &'a str, location: &'a str) -> Spec<'a> {
        Spec {
            name,
            grammar: Source { url: "https://example.com/g", revision },
            location,
            queries: Source { url: "https://example.com/q", revision: "abc" },
            queries_path: "runtime/queries",
            abi: 13..=15,
        }
    }

    #[test]
    fn rejects_unsafe_input() {
        assert!(validate(&spec("python", "v0.25.0", "")).is_ok());
        assert!(validate(&spec("tree_sitter_2", "abc", "grammars/x")).is_ok());
        assert!(validate(&spec("Python", "abc", "")).is_err());
        assert!(validate(&spec("../x", "abc", "")).is_err());
        assert!(validate(&spec("python", "--upload-pack=x", "")).is_err());
        assert!(validate(&spec("python", "abc", "../outside")).is_err());
        assert!(validate(&spec("python", "abc", "/abs")).is_err());
    }

    /// Fetches and compiles a real grammar; needs network, git and a C compiler.
    /// Run with: cargo test -p kevinvim-core -- --ignored
    #[test]
    #[ignore]
    fn installs_json_parser_and_queries() {
        let dest = std::env::temp_dir().join(format!("kevinvim-ts-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dest);
        let spec = Spec {
            name: "json",
            grammar: Source {
                url: "https://github.com/tree-sitter/tree-sitter-json",
                revision: "254c42a6476413b776221e03982ac8ae159eeb72",
            },
            location: "",
            queries: Source {
                url: "https://github.com/nvim-treesitter/nvim-treesitter",
                revision: "60c0f468de3e636fa660a419d537e8033aca4e39",
            },
            queries_path: "runtime/queries",
            abi: 13..=15,
        };
        let installed = install(&spec, &dest, &AtomicBool::new(false)).unwrap();
        assert!((13..=15).contains(&installed.abi));
        assert!(installed.queries.contains(&"highlights.scm".to_string()));
        assert!(dest.join("parser/json.so").is_file());
        assert!(dest.join("queries/json/highlights.scm").is_file());
        assert_eq!(
            fs::read_to_string(dest.join("parser-info/json.revision")).unwrap(),
            "254c42a6476413b776221e03982ac8ae159eeb72\n60c0f468de3e636fa660a419d537e8033aca4e39\n"
        );
        assert_eq!(fs::read_dir(dest.join(".build")).unwrap().count(), 0, "work directory is cleaned up");
        fs::remove_dir_all(&dest).unwrap();
    }
}
