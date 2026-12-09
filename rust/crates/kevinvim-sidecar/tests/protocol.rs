// Talks to the built sidecar binary over stdio, the way lua/rust/init.lua does.

use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::process::{ChildStdout, Command, Stdio};

/// Reads one frame: (id, status, payload).
fn read_frame(out: &mut BufReader<ChildStdout>) -> (u64, String, Vec<u8>) {
    let mut header = String::new();
    out.read_line(&mut header).unwrap();
    let fields: Vec<&str> = header.trim_end().split(' ').collect();
    let mut payload = vec![0; fields[2].parse().unwrap()];
    out.read_exact(&mut payload).unwrap();
    (fields[0].parse().unwrap(), fields[1].to_string(), payload)
}

#[test]
fn ping_list_dir_search_and_errors() {
    let root = std::env::temp_dir().join(format!("kevinvim-sidecar-{}", std::process::id()));
    let _ = fs::remove_dir_all(&root);
    fs::create_dir_all(root.join("sub")).unwrap();
    fs::write(root.join("file.txt"), "hello\n  hello world\n").unwrap();

    let mut child = Command::new(env!("CARGO_BIN_EXE_kevinvim-sidecar"))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut stdin = child.stdin.take().unwrap();
    let mut stdout = BufReader::new(child.stdout.take().unwrap());
    let mut send = |id: u64, command: &str, args: &[&str]| {
        let body = args.join("\0");
        write!(stdin, "{id} {command} {}\n{body}", body.len()).unwrap();
        stdin.flush().unwrap();
    };
    let root_str = root.to_str().unwrap();

    send(1, "ping", &[]);
    assert_eq!(read_frame(&mut stdout), (1, "ok".into(), b"pong".to_vec()));

    send(2, "list_dir", &[root_str]);
    assert_eq!(read_frame(&mut stdout), (2, "ok".into(), b"dsub\0ffile.txt\0".to_vec()));

    send(3, "search", &["files", root_str, "0", "1", "file", "0", "10"]);
    assert_eq!(read_frame(&mut stdout), (3, "ok".into(), b"1\x000\x001\0file.txt\x000-4\0".to_vec()));

    send(4, "search", &["content", root_str, "0", "1", "hello", "0", "10"]);
    let part = read_frame(&mut stdout);
    assert_eq!(part, (4, "part".into(), b"file.txt\x001\x000\0hello\x000-5\0file.txt\x002\x002\0hello world\x002-7\0".to_vec()));
    assert_eq!(read_frame(&mut stdout), (4, "ok".into(), b"2\x000\x001\0".to_vec()));

    send(5, "nope", &[]);
    assert_eq!(read_frame(&mut stdout), (5, "err".into(), b"unknown command: nope".to_vec()));

    drop(stdin); // closing stdin stops the server
    assert!(child.wait().unwrap().success());
    fs::remove_dir_all(&root).unwrap();
}
