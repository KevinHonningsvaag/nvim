// treesitter_install: build a tree-sitter parser and install its queries
// (engine: kevinvim_core::treesitter, used by lua/core/treesitter.lua).
//
// Request arguments: name, grammar url, grammar revision, location in the grammar
// repository ("" for the root), queries url, queries revision, queries path,
// destination directory, lowest and highest ABI version the editor can load.
//
// Response: "<abi>\0" followed by the installed query file names, NUL-separated.

use crate::Request;
use kevinvim_core::treesitter::{self, Source, Spec};
use std::io::{self, Write};
use std::path::Path;

pub fn install(request: &Request) -> io::Result<Vec<u8>> {
    let spec = Spec {
        name: request.str_arg(0)?,
        grammar: Source { url: request.str_arg(1)?, revision: request.str_arg(2)? },
        location: request.str_arg(3)?,
        queries: Source { url: request.str_arg(4)?, revision: request.str_arg(5)? },
        queries_path: request.str_arg(6)?,
        abi: request.parse_arg(8)?..=request.parse_arg(9)?,
    };
    let dest = Path::new(request.os_arg(7)?);
    let installed = treesitter::install(&spec, dest, request.cancel_flag())?;
    let mut out = Vec::new();
    let _ = write!(out, "{}\0", installed.abi);
    for name in installed.queries {
        out.extend_from_slice(name.as_bytes());
        out.push(0);
    }
    Ok(out)
}
