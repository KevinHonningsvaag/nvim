-- Statuslinja nederst i hvert vindu (erstatter lualine), med avrundede «piller»:
--   aktivt:   ( NORMAL) ( main)  filsti ●        2  1   lua  󰥔 15:19 ( Top  1:1)
--   inaktivt:  filsti ●                                                      1:1
-- Modusen har sterk farge; grenen og posisjonen får en dempet tone av samme farge.
-- I smale vinduer (f.eks. utforskeren) utelates gren, filtype og klokke.
local M = {}
local api = vim.api
local hl = require('ui.highlight')
local icons = require('ui.icons')
local modes = require('ui.mode')

local LEFT, RIGHT = '\u{e0b6}', '\u{e0b4}' --
local COMPACT_WIDTH = 70

-- Fargene i pillene, avledet av modusfargen og statuslinjas bakgrunn.
local function pill_groups(mode)
  local function colors()
    local color, base = hl.color(mode.color, 'fg'), hl.color('StatusLine', 'bg')
    return color, base, hl.blend(color, base, 0.25)
  end
  return {
    strong = hl.group('pill_' .. mode.kind, function()
      local color = colors()
      return { fg = hl.color('Normal:bg'), bg = color, bold = true }
    end),
    strong_edge = hl.group('pill_edge_' .. mode.kind, function()
      local color, base = colors()
      return { fg = color, bg = base }
    end),
    soft = hl.group('pill_soft_' .. mode.kind, function()
      local color, _, soft = colors()
      return { fg = color, bg = soft }
    end),
    soft_edge = hl.group('pill_soft_edge_' .. mode.kind, function()
      local _, base, soft = colors()
      return { fg = soft, bg = base }
    end),
  }
end

local function pill(text, body, edge)
  return ('%%#%s#%s%%#%s#%s%%#%s#%s'):format(edge, LEFT, body, text, edge, RIGHT)
end

-- Gitgrein per buffer. Leses fra .git/HEAD og glemmes når du bytter vindu
-- eller kommer tilbake til editoren (f.eks. etter checkout i lazygit).
local branches = {}

local function read_branch(dir)
  local git = vim.fs.find('.git', { upward = true, path = dir })[1]
  if not git then return false end
  if vim.fn.isdirectory(git) == 0 then -- worktree/submodul: .git er en fil som peker videre
    local file = io.open(git)
    local line = file and file:read('*l')
    if file then file:close() end
    local gitdir = line and line:match('^gitdir:%s*(.-)%s*$')
    if not gitdir then return false end
    git = gitdir:sub(1, 1) == '/' and gitdir or vim.fs.dirname(git) .. '/' .. gitdir
  end
  local file = io.open(git .. '/HEAD')
  if not file then return false end
  local head = file:read('*l') or ''
  file:close()
  return head:match('^ref: refs/heads/(.+)$') or head:sub(1, 7)
end

local function branch(buf)
  if branches[buf] == nil then
    local name = api.nvim_buf_get_name(buf)
    local dir = (vim.bo[buf].buftype == '' and name ~= '') and vim.fs.dirname(name) or vim.fn.getcwd()
    branches[buf] = read_branch(dir)
  end
  return branches[buf]
end

local panels = { left_panel_files = 'Files', left_panel_git = 'Git', left_panel_github = 'GitHub' }

local function label(buf, compact)
  local name = api.nvim_buf_get_name(buf)
  local buftype = vim.bo[buf].buftype
  if buftype == '' then
    return name == '' and '[No Name]' or vim.fn.fnamemodify(name, compact and ':t' or ':~:.')
  end
  for var, title in pairs(panels) do
    if vim.t[var] == buf then return title end
  end
  if buftype == 'terminal' then return 'Terminal' end
  return vim.bo[buf].filetype ~= '' and vim.bo[buf].filetype or buftype
end

-- ● for ulagrede endringer,  for filer som ikke kan endres.
local function flags(buf, base)
  local result = ''
  if vim.bo[buf].buftype ~= '' then return result end
  if vim.bo[buf].modified then
    result = result .. '%#' .. hl.mix('DiagnosticWarn', base) .. '# ●'
  end
  if vim.bo[buf].readonly or not vim.bo[buf].modifiable then
    result = result .. '%#' .. hl.mix('Comment', base) .. '# \u{f023}'
  end
  return result
end

local severities = {
  { vim.diagnostic.severity.ERROR, 'DiagnosticError', '\u{f057}' },
  { vim.diagnostic.severity.WARN, 'DiagnosticWarn', '\u{f071}' },
  { vim.diagnostic.severity.INFO, 'DiagnosticInfo', '\u{f05a}' },
  { vim.diagnostic.severity.HINT, 'DiagnosticHint', '\u{f0eb}' },
}

-- Antall feil/advarsler/info/hint, bare de som finnes.
local function diagnostics(buf)
  local counts, result = vim.diagnostic.count(buf), {}
  for _, entry in ipairs(severities) do
    local count = counts[entry[1]]
    if count and count > 0 then
      table.insert(result, ('%%#%s#%s %d '):format(hl.mix(entry[2], 'StatusLine'), entry[3], count))
    end
  end
  return table.concat(result)
end

function M.render()
  local win = vim.g.statusline_winid
  local buf = api.nvim_win_get_buf(win)
  local compact = api.nvim_win_get_width(win) < COMPACT_WIDTH
  local text = label(buf, compact):gsub('%%', '%%%%')
  if win ~= api.nvim_get_current_win() then
    return '%#StatusLineNC#  %<' .. text .. flags(buf, 'StatusLineNC') .. '%#StatusLineNC#%=%l:%v  '
  end

  local mode = modes.current()
  local groups = pill_groups(mode)
  local result = { pill(' ' .. mode.icon .. ' ' .. mode.name .. ' ', groups.strong, groups.strong_edge) }

  local head = not compact and branch(buf)
  if head then
    table.insert(result, '%#StatusLine# ' .. pill(' \u{e725} ' .. head:gsub('%%', '%%%%') .. ' ', groups.soft, groups.soft_edge))
  end
  table.insert(result, '%#StatusLine#  %<' .. text .. flags(buf, 'StatusLine') .. '%#StatusLine#%=')
  table.insert(result, diagnostics(buf))

  if not compact then
    local filetype = vim.bo[buf].filetype
    if filetype ~= '' and vim.bo[buf].buftype == '' then
      local icon, group = icons.get(vim.fs.basename(api.nvim_buf_get_name(buf)))
      if icon ~= '' then
        table.insert(result, '%#' .. (group and hl.mix(group, 'StatusLine') or 'StatusLine') .. '# ' .. icon)
      end
      table.insert(result, '%#StatusLine# ' .. filetype .. ' ')
    end
    table.insert(result, '%#' .. hl.mix('Comment', 'StatusLine') .. '# 󰥔 ' .. os.date('%H:%M') .. ' ')
  end

  table.insert(result, ('%%#StatusLine# %%#%s#%s%%#%s# %%P %%#%s# %%l:%%v %%#%s#%s'):format(
    groups.soft_edge, LEFT, groups.soft, groups.strong, groups.strong_edge, RIGHT))
  return table.concat(result)
end

function M.setup()
  modes.setup()
  vim.o.statusline = "%!v:lua.require'ui.statusline'.render()"
  local group = api.nvim_create_augroup('KevinVimStatusline', { clear = true })
  api.nvim_create_autocmd({ 'ModeChanged', 'DiagnosticChanged' }, {
    group = group, callback = function() vim.cmd.redrawstatus() end,
  })
  api.nvim_create_autocmd({ 'BufEnter', 'WinEnter', 'FocusGained', 'DirChanged', 'TermLeave' }, {
    group = group, callback = function() branches = {} end,
  })
  -- Klokka: tegn statuslinjene på nytt hvert minuttskifte.
  local timer = assert(vim.uv.new_timer())
  timer:start((60 - os.date('*t').sec) * 1000, 60000, vim.schedule_wrap(function()
    vim.cmd.redrawstatus({ bang = true })
  end))
end

return M
