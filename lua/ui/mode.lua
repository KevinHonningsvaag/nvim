-- Modusene: navn, ikon og farge. Brukes av statuslinja og markøren, så
-- én modus har samme farge overalt. Fargene hentes fra temaets grupper.
local M = {}
local api = vim.api
local hl = require('ui.highlight')

local kinds = {
  normal   = { color = 'Function',        icon = '\u{e62b}' }, -- blå,    vim-logo
  insert   = { color = 'String',          icon = '\u{f040}' }, -- grønn,  blyant
  visual   = { color = 'Statement',       icon = '\u{f06e}' }, -- lilla,  øye
  replace  = { color = 'DiagnosticError', icon = '\u{f0ec}' }, -- rød,    bytt
  command  = { color = 'Constant',        icon = '\u{f120}' }, -- oransje, >_
  terminal = { color = 'Type',            icon = '\u{f489}' }, -- gul,    terminal
}

local modes = {
  n = { 'NORMAL', 'normal' }, no = { 'O-PENDING', 'normal' },
  v = { 'VISUAL', 'visual' }, V = { 'V-LINE', 'visual' }, ['\22'] = { 'V-BLOCK', 'visual' },
  s = { 'SELECT', 'visual' }, S = { 'S-LINE', 'visual' }, ['\19'] = { 'S-BLOCK', 'visual' },
  i = { 'INSERT', 'insert' }, R = { 'REPLACE', 'replace' },
  c = { 'COMMAND', 'command' }, r = { 'PROMPT', 'command' }, ['!'] = { 'SHELL', 'command' },
  t = { 'TERMINAL', 'terminal' },
}

-- Gjeldende modus: { name = 'NORMAL', kind = 'normal', icon = '', color = 'Function' }.
function M.current()
  local mode = api.nvim_get_mode().mode
  local entry = modes[mode:sub(1, 2)] or modes[mode:sub(1, 1)] or modes.n
  local kind = kinds[entry[2]]
  return { name = entry[1], kind = entry[2], icon = kind.icon, color = kind.color }
end

-- Markør i modusfarge: blokk i normal/visual, strek i insert, understrek i replace.
-- Terminalen må støtte markørfarge (kitty, WezTerm, Ghostty, iTerm2).
local function cursor_group(kind)
  return 'KevinCursor_' .. kind
end

local function define_cursors()
  local text = hl.color('Normal:bg')
  for kind, spec in pairs(kinds) do
    local color = hl.color(spec.color, 'fg')
    api.nvim_set_hl(0, cursor_group(kind), { fg = text, bg = color })
  end
end

function M.setup()
  define_cursors()
  api.nvim_create_autocmd('ColorScheme', {
    group = api.nvim_create_augroup('KevinVimModeCursor', { clear = true }),
    callback = define_cursors,
  })
  vim.o.guicursor = table.concat({
    'n-sm:block-' .. cursor_group('normal'),
    'v:block-' .. cursor_group('visual'),
    'i-ci-ve:ver25-' .. cursor_group('insert'),
    'r-cr:hor20-' .. cursor_group('replace'),
    'o:hor50-' .. cursor_group('normal'),
    'c:block-' .. cursor_group('command'),
    't:block-blinkon500-blinkoff500-' .. cursor_group('terminal'),
  }, ',')
end

return M
