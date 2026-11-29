-- Mason: åpne med :Mason for å installere/oppdatere verktøy
require('mason').setup({})

-- mason-lspconfig: aktiver automatisk LSP-servere som er installert via Mason
require('mason-lspconfig').setup({
  ensure_installed = { 'basedpyright', 'ruff' },
  automatic_enable = true,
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
