-- Språkservere og verktøyene de trenger. Konfigurasjonen for hver server ligger i
-- lsp/<navn>.lua. Verktøyene installeres med systemets pakkeverktøy (ikke Mason);
-- :Tools viser hva som er installert og kommandoen for det som mangler.
--
-- Listen tilsvarer det språkutvidelsene (i Python) senere skal deklarere.
local M = {}

M.tools = {
  -- Python. ty/basedpyright startes av languages/python/lsp.lua (:PythonLsp).
  { bin = 'ruff', install = 'uv tool install ruff', lsp = 'ruff' },
  { bin = 'ty', install = 'uv tool install ty' },
  { bin = 'basedpyright-langserver', install = 'uv tool install basedpyright' },
  -- Lua
  { bin = 'lua-language-server', install = 'brew install lua-language-server', lsp = 'lua_ls' },
  -- Rust
  { bin = 'rust-analyzer', install = 'rustup component add rust-analyzer', lsp = 'rust_analyzer' },
  -- Shell
  { bin = 'bash-language-server', install = 'brew install bash-language-server', lsp = 'bashls' },
  { bin = 'shellcheck', install = 'brew install shellcheck' },
}

local function installed(tool)
  return vim.fn.executable(tool.bin) == 1
end

-- :Tools: ✓ installert (med sti) / ✗ mangler (med installasjonskommando).
local function show()
  local chunks = {}
  for _, tool in ipairs(M.tools) do
    if installed(tool) then
      vim.list_extend(chunks, { { '  ✓ ', 'DiagnosticOk' }, { tool.bin }, { '  ' .. vim.fn.exepath(tool.bin) .. '\n', 'Comment' } })
    else
      vim.list_extend(chunks, { { '  ✗ ', 'DiagnosticError' }, { tool.bin }, { '  ' .. tool.install .. '\n', 'Comment' } })
    end
  end
  chunks[#chunks][1] = chunks[#chunks][1]:gsub('\n$', '')
  vim.api.nvim_echo(chunks, true, {})
end

function M.setup()
  -- Start bare servere som er installert; de andre ville gitt feil hver gang en fil åpnes.
  for _, tool in ipairs(M.tools) do
    if tool.lsp and installed(tool) then vim.lsp.enable(tool.lsp) end
  end
  vim.api.nvim_create_user_command('Tools', show, { desc = 'Show installed and missing language tools' })

  -- Diagnostikk: virtuell tekst inline, tegn i signkolonnen, understreking og popup ved hover
  vim.diagnostic.config({
    virtual_text = true,
    signs = true,
    underline = true,
    update_in_insert = false,
    severity_sort = true,
    float = { border = 'rounded', source = true },
  })
end

return M
