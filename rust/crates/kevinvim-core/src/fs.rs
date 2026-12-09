//! Filesystem helpers for the file explorer.

use std::ffi::OsString;
use std::fs;
use std::io;
use std::path::Path;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DirEntry {
    pub name: OsString,
    /// A directory, or a symlink to one.
    pub directory: bool,
}

/// The entries of `directory`: directories first, then by name.
pub fn list_dir(directory: &Path) -> io::Result<Vec<DirEntry>> {
    let mut entries = Vec::new();
    for entry in fs::read_dir(directory)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        let directory = kind.is_dir() || (kind.is_symlink() && entry.path().is_dir());
        entries.push(DirEntry { name: entry.file_name(), directory });
    }
    entries.sort_unstable_by(|a, b| b.directory.cmp(&a.directory).then_with(|| a.name.cmp(&b.name)));
    Ok(entries)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn directories_first_then_by_name() {
        let root = std::env::temp_dir().join(format!("kevinvim-core-fs-{}", std::process::id()));
        fs::create_dir_all(root.join("b_dir")).unwrap();
        fs::create_dir_all(root.join("d_dir")).unwrap();
        fs::write(root.join("a_file"), "").unwrap();
        fs::write(root.join("c_file"), "").unwrap();
        #[cfg(unix)]
        std::os::unix::fs::symlink(root.join("b_dir"), root.join("e_link")).unwrap();

        let names: Vec<(String, bool)> = list_dir(&root)
            .unwrap()
            .into_iter()
            .map(|entry| (entry.name.to_string_lossy().into_owned(), entry.directory))
            .collect();
        fs::remove_dir_all(&root).unwrap();

        let mut expected = vec![("b_dir", true), ("d_dir", true)];
        if cfg!(unix) {
            expected.push(("e_link", true));
        }
        expected.extend([("a_file", false), ("c_file", false)]);
        let expected: Vec<(String, bool)> = expected.into_iter().map(|(n, d)| (n.to_string(), d)).collect();
        assert_eq!(names, expected);
    }
}
