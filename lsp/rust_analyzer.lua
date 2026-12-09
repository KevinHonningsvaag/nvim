-- rust-analyzer. Roten er cargo-workspacet (der Cargo.lock ligger), så alle
-- crates i et workspace deler én server. Installer: rustup component add rust-analyzer
return {
  cmd = { 'rust-analyzer' },
  filetypes = { 'rust' },
  root_dir = function(buf, on_dir)
    on_dir(vim.fs.root(buf, { 'Cargo.lock', 'rust-project.json' }) or vim.fs.root(buf, { 'Cargo.toml', '.git' }))
  end,
}
