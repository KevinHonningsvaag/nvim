-- Mason: åpne med :Mason for å installere/oppdatere verktøy
require('mason').setup({})

-- mason-lspconfig: aktiver automatisk LSP-servere som er installert via Mason.
-- Python-typesjekkerne (ty/basedpyright) unntas: bare den valgte skal kjøre,
-- og den startes av languages/python/lsp.lua (:PythonLsp for å bytte).
require('mason-lspconfig').setup({
  ensure_installed = { 'basedpyright', 'ty', 'ruff' },
  automatic_enable = { exclude = { 'basedpyright', 'ty' } },
})

-- Diagnostikk: vis varslinger som virtuell tekst inline (som kommentarer),
-- pluss tegn i signkolonnen, understreking og popup ved hover
vim.diagnostic.config({
  virtual_text = true,
  signs = true,
  underline = true,
  update_in_insert = false,
  severity_sort = true,
  float = { border = 'rounded', source = true },
})
