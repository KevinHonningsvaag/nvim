-- Tablinja øverst: åpne filer (som bufferline), med plass over venstrepanelet.
-- Vises bare når mer enn én fil eller tab er åpen.
--   klikk: vis fila   midtklikk / 󰅖: lukk   ●: ulagrede endringer
local M = {}
local api = vim.api
local buffers = require('ui.buffers')
local hl = require('ui.highlight')
local icons = require('ui.icons')

local panels = { { 'left_panel_files', 'Files' }, { 'left_panel_git', 'Git' }, { 'left_panel_github', 'GitHub' } }

-- Tittel over venstrepanelet, like bred som panelet, så filene står over koden.
local function offset()
  for _, panel in ipairs(panels) do
    local buf = vim.t[panel[1]]
    local win = buf and vim.fn.bufwinid(buf) or -1
    if win ~= -1 and api.nvim_win_get_position(win)[2] == 0 and api.nvim_win_get_width(win) < vim.o.columns then
      local width = api.nvim_win_get_width(win)
      local title = ' ' .. panel[2]
      return '%#' .. hl.mix('Directory', 'TabLineFill', true) .. '#' .. title
        .. string.rep(' ', width - #title) .. '%#' .. hl.mix('WinSeparator', 'TabLineFill') .. '#│', width + 1
    end
  end
  return '', 0
end

-- Filnavn, med foreldremappa der to åpne filer heter det samme.
local function names(bufs)
  local result, count = {}, {}
  for _, buf in ipairs(bufs) do
    local path = api.nvim_buf_get_name(buf)
    result[buf] = path == '' and '[No Name]' or vim.fs.basename(path)
    count[result[buf]] = (count[result[buf]] or 0) + 1
  end
  for _, buf in ipairs(bufs) do
    local path = api.nvim_buf_get_name(buf)
    if path ~= '' and count[result[buf]] > 1 then
      result[buf] = vim.fs.basename(vim.fs.dirname(path)) .. '/' .. result[buf]
    end
  end
  return result
end

local function item(buf, name, selected, label)
  local base = selected and 'TabLineSel' or 'TabLine'
  local icon, group = icons.get(name)
  if label then icon, group = label, 'DiagnosticError' end
  local close = vim.bo[buf].modified and '●' or '󰅖'
  local text = {
    '%#', base, '#%', buf, '@v:lua.KevinTablineClick@ ',
    icon ~= '' and ('%#' .. (group and hl.mix(group, base, label ~= nil) or base) .. '#' .. icon .. '%#' .. base .. '# ') or '',
    name:gsub('%%', '%%%%'), ' %X%', buf, '@v:lua.KevinTablineClose@', close, '%X ',
  }
  local width = 4 + api.nvim_strwidth(name) + api.nvim_strwidth(close) + (icon ~= '' and api.nvim_strwidth(icon) + 1 or 0)
  return { text = table.concat(text), width = width }
end

-- Hvilke filer får plass: alle, eller et utsnitt rundt den valgte.
local function visible(items, selected, space)
  local total = 0
  for _, entry in ipairs(items) do total = total + entry.width end
  if total <= space then return 1, #items end
  space = space - 2 -- plass til ‹ og ›
  local first, last, used = selected, selected, items[selected].width
  repeat
    local grew = false
    if last < #items and used + items[last + 1].width <= space then
      last, used, grew = last + 1, used + items[last + 1].width, true
    end
    if first > 1 and used + items[first - 1].width <= space then
      first, used, grew = first - 1, used + items[first - 1].width, true
    end
  until not grew
  return first, last
end

local function tabs()
  local pages = api.nvim_list_tabpages()
  if #pages < 2 then return '' end
  local result, current = {}, api.nvim_get_current_tabpage()
  for i, page in ipairs(pages) do
    table.insert(result, ('%%#%s#%%%dT %d %%T'):format(page == current and 'TabLineSel' or 'TabLine', i, i))
  end
  return table.concat(result)
end

function M.render()
  local bufs = buffers.list()
  local current, labels, display = buffers.current(), buffers.labels, names(bufs)
  local left, left_width = offset()
  local right = tabs()
  local items, selected = {}, 1
  for i, buf in ipairs(bufs) do
    items[i] = item(buf, display[buf], buf == current, labels and labels[buf])
    if buf == current then selected = i end
  end
  local result = { left }
  if #items > 0 then
    local space = vim.o.columns - left_width - api.nvim_eval_statusline(right, { use_tabline = true }).width
    local first, last = visible(items, selected, space)
    if first > 1 then table.insert(result, '%#TabLineFill#‹') end
    for i = first, last do table.insert(result, items[i].text) end
    if last < #items then table.insert(result, '%#TabLineFill#›') end
  end
  table.insert(result, '%#TabLineFill#%=' .. right)
  return table.concat(result)
end

function _G.KevinTablineClick(buf, _, button)
  vim.schedule(function()
    if button == 'm' then buffers.close(buf) else buffers.show(buf) end
  end)
end

function _G.KevinTablineClose(buf)
  vim.schedule(function() buffers.close(buf) end)
end

function M.setup()
  vim.o.tabline = "%!v:lua.require'ui.tabline'.render()"
  local function update()
    if buffers.labels then return end
    local needed = #buffers.list() > 1 or #api.nvim_list_tabpages() > 1
    vim.o.showtabline = needed and 2 or 0
  end
  update()
  local group = api.nvim_create_augroup('KevinVimTabline', { clear = true })
  -- Ved BufDelete er bufferen fortsatt listet; tell etterpå.
  api.nvim_create_autocmd({ 'BufAdd', 'BufDelete', 'BufWipeout', 'BufEnter', 'TermOpen', 'TabNew', 'TabClosed' }, {
    group = group, callback = vim.schedule_wrap(update),
  })
  api.nvim_create_autocmd('OptionSet', { group = group, pattern = 'buflisted', callback = vim.schedule_wrap(update) })
  api.nvim_create_autocmd({ 'BufModifiedSet', 'WinResized', 'WinNew', 'WinClosed' }, {
    group = group, callback = vim.schedule_wrap(function() vim.cmd.redrawtabline() end),
  })
end

return M
