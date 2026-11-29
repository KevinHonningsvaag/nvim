local M = {}
local method = 'textDocument/inlayHint'
local query

local function literal_query()
  if not require('languages.python.treesitter').load_parser() then return nil end
  query = vim.treesitter.query.parse('python', [[
    (assignment !type left: (identifier) right: [
      (integer) @int (float) @float (true) @bool (false) @bool (string) @str
    ])
  ]])
  return query
end

-- BasedPyright utelater enkelte literaltyper. Suppler bare der serveren ikke ga et hint.
function M.on_hints(err, hints, ctx)
  local buf = ctx.bufnr
  local client = vim.lsp.get_client_by_id(ctx.client_id)
  if err or not client or not vim.api.nvim_buf_is_loaded(buf)
    or ctx.version ~= vim.lsp.util.buf_versions[buf] or not vim.lsp.inlay_hint.is_enabled({ bufnr = buf }) then
    return vim.lsp.handlers[method](err, hints, ctx)
  end
  local literals = query or literal_query()
  if not literals then return vim.lsp.handlers[method](err, hints, ctx) end

  hints = hints or {}
  local occupied = {}
  for _, hint in ipairs(hints) do
    occupied[hint.position.line .. ':' .. hint.position.character] = true
  end
  local tree = vim.treesitter.get_parser(buf, 'python'):parse()[1]
  local range = ctx.params.range
  for id, value in literals:iter_captures(tree:root(), buf, range.start.line, range['end'].line + 1) do
    local name = value:parent():field('left')[1]
    local row, col = name:end_()
    local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
    local char = vim.str_utfindex(line, client.offset_encoding, col)
    if not occupied[row .. ':' .. char] then
      local kind = literals.captures[id]
      if kind == 'str' then
        local prefix = vim.treesitter.get_node_text(value:named_child(0), buf)
        if prefix:lower():find('b', 1, true) then kind = 'bytes' end
      elseif kind ~= 'bool' and vim.treesitter.get_node_text(value, buf):match('[jJ]$') then
        kind = 'complex'
      end
      table.insert(hints, { position = { line = row, character = char }, label = ': ' .. kind, kind = 1 })
    end
  end
  return vim.lsp.handlers[method](nil, hints, ctx)
end

return M
