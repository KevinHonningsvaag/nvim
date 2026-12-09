-- basedpyright: typesjekker for Python (alternativ til ty, bytt med :PythonLsp).
-- Installer: uv tool install basedpyright
return {
  cmd = { 'basedpyright-langserver', '--stdio' },
  filetypes = { 'python' },
  root_markers = {
    'pyrightconfig.json', 'pyproject.toml', 'setup.py', 'setup.cfg', 'requirements.txt', 'Pipfile', '.git',
  },
  settings = {
    basedpyright = {
      -- useLibraryCodeForTypes settes ikke her: det ville overstyrt prosjektets pyproject.toml.
      analysis = { autoSearchPaths = true, diagnosticMode = 'openFilesOnly' },
      disableTaggedHints = true,
    },
  },
  handlers = { ['textDocument/inlayHint'] = require('languages.python.literal_hints').on_hints },
}
