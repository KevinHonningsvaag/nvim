-- ruff: lint og formatering for Python. Kjører ved siden av ty/basedpyright.
-- Leser prosjektets pyproject.toml / ruff.toml. Installer: uv tool install ruff
return {
  cmd = { 'ruff', 'server' },
  filetypes = { 'python' },
  root_markers = { 'pyproject.toml', 'ruff.toml', '.ruff.toml', '.git' },
}
