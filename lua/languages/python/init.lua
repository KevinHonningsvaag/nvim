-- Tree-sitter (parser og fargelegging) settes opp i core/treesitter.lua.
-- Typesjekker: ty (standard) eller basedpyright, bytt med :PythonLsp
require('languages.python.lsp').setup()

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
