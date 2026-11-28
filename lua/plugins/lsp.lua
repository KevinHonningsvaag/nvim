-- Mason: åpne med :Mason for å installere/oppdatere verktøy
require('mason').setup({})

vim.lsp.config('basedpyright', {
  handlers = { ['textDocument/inlayHint'] = require('python_literal_hints').on_hints },
})

-- mason-lspconfig: aktiver automatisk LSP-servere som er installert via Mason
require('mason-lspconfig').setup({
  ensure_installed = { 'basedpyright', 'ruff' },
  automatic_enable = true,
})

-- Formater Python-filer før de skrives til disk. Ruff leser prosjektets pyproject.toml.
vim.api.nvim_create_autocmd('BufWritePre', {
  group = vim.api.nvim_create_augroup('KevinVimRuffFormat', { clear = true }),
  callback = function(event)
    if vim.bo[event.buf].filetype ~= 'python' or vim.bo[event.buf].buftype ~= '' then return end
    local ruff = vim.lsp.get_clients({ bufnr = event.buf, name = 'ruff', method = 'textDocument/formatting' })[1]
    if ruff then
      vim.lsp.buf.format({ bufnr = event.buf, id = ruff.id, async = false, timeout_ms = 2000 })
    end
  end,
})

-- Vis utledede typer som grå hint i Python-filer.
vim.api.nvim_create_autocmd('LspAttach', {
  callback = function(event)
    if vim.bo[event.buf].filetype ~= 'python' then return end
    local client = vim.lsp.get_client_by_id(event.data.client_id)
    if client and client:supports_method('textDocument/inlayHint', event.buf) then
      vim.lsp.inlay_hint.enable(true, { bufnr = event.buf })
    end
  end,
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
