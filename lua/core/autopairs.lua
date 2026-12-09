-- Automatiske par i insert mode (erstatter nvim-autopairs):
--   (  [  {  "  '  `   setter inn lukketegnet også, markøren havner i midten
--   ) ] } " ' `         hopper over lukketegnet hvis det står rett etter markøren
--   <BS>                mellom et tomt par sletter begge
--   <CR>                mellom (), [] eller {} gir en innrykket linje i midten
--   """ ''' ```         tredje anførselstegn lager en blokk: """|"""
--
-- Par settes ikke inn foran tekst (f.eks. ( foran et ord), og anførselstegn ikke
-- rett etter en bokstav (don't) eller en backslash. <C-g>U holder angre og . intakt.
local M = {}

local brackets = { ['('] = ')', ['['] = ']', ['{'] = '}' }
local quotes = { ['"'] = true, ["'"] = true, ['`'] = true }
local closers = { [')'] = true, [']'] = true, ['}'] = true }

-- Filtyper der et tegn ikke skal pares: Rust-livstider ('a) og Lisp/queries ('sym).
local skip_pairs = {
  rust = { ["'"] = true },
  scheme = { ["'"] = true },
  query = { ["'"] = true },
  lisp = { ["'"] = true },
}
-- Buffere uten par: søkefeltet i ui/search.lua.
local disabled_filetypes = { ['kevinsearch-prompt'] = true }

local LEFT, RIGHT = '<C-g>U<Left>', '<C-g>U<Right>'

local function enabled()
  return vim.bo.buftype ~= 'prompt' and not disabled_filetypes[vim.bo.filetype]
end

-- Tegnene før og etter markøren (bytes; parene er ASCII).
local function around()
  local line, col = vim.api.nvim_get_current_line(), vim.api.nvim_win_get_cursor(0)[2]
  return line:sub(col, col), line:sub(col + 1, col + 1), line:sub(1, col)
end

-- Par settes bare inn når det ikke står tekst rett etter markøren.
local function free(next)
  return next == '' or next:match('[%s%)%]%},;:]') ~= nil
end

local function open(char)
  if not enabled() or (skip_pairs[vim.bo.filetype] or {})[char] then return char end
  local _, next = around()
  if not free(next) then return char end
  return char .. brackets[char] .. LEFT
end

local function close(char)
  local _, next = around()
  if enabled() and next == char then return RIGHT end
  return char
end

local function quote(char)
  if not enabled() or (skip_pairs[vim.bo.filetype] or {})[char] then return char end
  local prev, next, before = around()
  if next == char then return RIGHT end
  if before:sub(-2) == char .. char then
    -- Tredje tegn: """|""" (Python-docstring, Markdown-kodeblokk).
    return char .. char:rep(3) .. LEFT:rep(3)
  end
  if prev:match('[%w\\]') or not free(next) then return char end
  return char .. char .. LEFT
end

local function backspace()
  local prev, next = around()
  if enabled() and next ~= '' and (brackets[prev] == next or (quotes[prev] and prev == next)) then
    return '<BS><Del>'
  end
  return '<BS>'
end

local function enter()
  local prev, next = around()
  if enabled() and next ~= '' and brackets[prev] == next then
    return '<CR><C-o>O'
  end
  return '<CR>'
end

-- Tastene som <CR> gir utenfor completion-menyen (brukes av core/completion.lua).
M.enter = enter

function M.setup()
  local function map(lhs, rhs)
    vim.keymap.set('i', lhs, rhs, { expr = true, desc = 'Autopairs' })
  end
  for char in pairs(brackets) do map(char, function() return open(char) end) end
  for char in pairs(closers) do map(char, function() return close(char) end) end
  for char in pairs(quotes) do map(char, function() return quote(char) end) end
  map('<BS>', backspace)
  map('<CR>', enter)
end

return M
