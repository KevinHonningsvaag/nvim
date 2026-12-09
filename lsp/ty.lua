-- ty: Astrals typesjekker og språkserver for Python (standardvalget).
-- Bytt mellom ty og basedpyright med :PythonLsp. Installer: uv tool install ty
return {
  cmd = { 'ty', 'server' },
  filetypes = { 'python' },
  root_markers = { 'ty.toml', 'pyproject.toml', 'setup.py', 'setup.cfg', 'requirements.txt', '.git' },
}
