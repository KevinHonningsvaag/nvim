-- Tastehint (erstatter which-key): trykk <leader>, og etter et kort opphold vises en
-- popup nede i høyre hjørne med tastene du kan trykke videre. Skriver du raskt,
-- kjøres snarveien uten at popupen vises.
--   <Esc>  lukk   <BS>  ett nivå opp
--
-- Grupper (f.eks. <leader>g = Git) navngis med M.groups(), se core/keymaps.lua.
-- Snarveiene og beskrivelsene hentes fra mappingene selv (desc).
local M = {}
local api = vim.api

local DELAY = 200 -- ms før popupen vises
local SEPARATOR = '➜'
local names = {} -- rå tastesekvens -> gruppenavn

-- Navn på grupper av snarveier: { ['<leader>g'] = 'Git', ... }.
function M.groups(groups)
  for lhs, name in pairs(groups) do names[vim.keycode(lhs)] = name end
end

-- Første tast i en rå tastesekvens (spesialtaster er tre bytes som starter med 0x80).
local function first_key(raw)
  if raw:byte(1) == 0x80 then return raw:sub(1, 3) end
  return vim.fn.strcharpart(raw, 0, 1)
end

-- Normal mode-mappinger, de bufferlokale foran de globale, med rå tastesekvens som nøkkel.
local function mappings(trigger)
  local result = {}
  for _, list in ipairs({ api.nvim_get_keymap('n'), api.nvim_buf_get_keymap(0, 'n') }) do
    for _, map in ipairs(list) do
      local raw = map.lhsraw or vim.keycode(map.lhs)
      if raw ~= trigger and not map.lhs:find('<Plug>', 1, true) then result[raw] = map end
    end
  end
  return result
end

-- Tastene som kan følge `prefix`: { key, label, group }.
local function entries(maps, prefix)
  local found = {}
  for raw, map in pairs(maps) do
    if #raw > #prefix and vim.startswith(raw, prefix) then
      local key = first_key(raw:sub(#prefix + 1))
      local entry = found[key] or { key = key }
      if #raw == #prefix + #key then
        entry.label = entry.label or map.desc or map.rhs or ''
      else
        entry.group = true
      end
      found[key] = entry
    end
  end
  local list = {}
  for key, entry in pairs(found) do
    if entry.group then entry.label = '+' .. (names[prefix .. key] or entry.label or 'more') end
    table.insert(list, entry)
  end
  table.sort(list, function(a, b)
    local la, lb = a.key:lower(), b.key:lower()
    if la ~= lb then return la < lb end
    return a.key < b.key
  end)
  return list
end

local popup = { win = nil, buf = nil }
local ns = api.nvim_create_namespace('kevinvim-keyhints')

local function close()
  if popup.win and api.nvim_win_is_valid(popup.win) then api.nvim_win_close(popup.win, true) end
  popup.win = nil
end

local function render(prefix, list)
  if not (popup.buf and api.nvim_buf_is_valid(popup.buf)) then
    popup.buf = api.nvim_create_buf(false, true)
    vim.bo[popup.buf].bufhidden = 'hide'
  end
  local key_width, label_width = 1, 1
  for _, entry in ipairs(list) do
    key_width = math.max(key_width, api.nvim_strwidth(vim.fn.keytrans(entry.key)))
    label_width = math.max(label_width, api.nvim_strwidth(entry.label))
  end
  label_width = math.min(label_width, 40)
  local lines, marks = {}, {}
  for i, entry in ipairs(list) do
    local key = vim.fn.keytrans(entry.key)
    local label = vim.fn.strcharpart(entry.label, 0, label_width)
    local left = ' ' .. string.rep(' ', key_width - api.nvim_strwidth(key)) .. key .. ' '
    lines[i] = left .. SEPARATOR .. ' ' .. label .. ' '
    marks[i] = { #left, #left + #SEPARATOR, entry.group }
  end
  api.nvim_buf_set_lines(popup.buf, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(popup.buf, ns, 0, -1)
  for i, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(popup.buf, ns, i - 1, 0, { end_col = mark[1], hl_group = 'KevinKeysKey' })
    api.nvim_buf_set_extmark(popup.buf, ns, i - 1, mark[1], { end_col = mark[2], hl_group = 'KevinKeysSeparator' })
    api.nvim_buf_set_extmark(popup.buf, ns, i - 1, mark[2], {
      end_col = #lines[i], hl_group = mark[3] and 'KevinKeysGroup' or 'KevinKeysDesc',
    })
  end
  local width = 0
  for _, line in ipairs(lines) do width = math.max(width, api.nvim_strwidth(line)) end
  local config = {
    relative = 'editor', anchor = 'SE',
    -- Nederst til høyre, rett over statuslinja og kommandolinja.
    row = vim.o.lines - vim.o.cmdheight - (vim.o.laststatus > 0 and 1 or 0),
    col = vim.o.columns,
    width = width, height = math.min(#lines, math.max(1, vim.o.lines - vim.o.cmdheight - 4)),
    style = 'minimal', border = 'rounded', zindex = 250, focusable = false,
    title = ' ' .. vim.fn.keytrans(prefix) .. ' ', title_pos = 'center',
    footer = ' <Esc> close  <BS> back ', footer_pos = 'center',
  }
  if popup.win and api.nvim_win_is_valid(popup.win) then
    api.nvim_win_set_config(popup.win, config)
  else
    config.noautocmd = true
    popup.win = api.nvim_open_win(popup.buf, false, config)
    vim.wo[popup.win].winhighlight = 'NormalFloat:KevinKeysKey,FloatBorder:KevinKeysBorder,FloatTitle:KevinKeysGroup'
  end
  vim.cmd.redraw()
end

-- Kjør mappingen for `raw` slik den er definert (callback, expr eller rhs).
local function execute(map)
  if map.callback then
    local result = map.callback()
    if map.expr == 1 and type(result) == 'string' then
      api.nvim_feedkeys(vim.keycode(result), map.noremap == 1 and 'n' or 'm', false)
    end
  elseif map.rhs and map.rhs ~= '' then
    local keys = map.expr == 1 and api.nvim_eval(map.rhs) or map.rhs
    api.nvim_feedkeys(vim.keycode(keys), map.noremap == 1 and 'n' or 'm', false)
  end
end

local ESC, BS = vim.keycode('<Esc>'), vim.keycode('<BS>')

function M.trigger(trigger)
  local maps = mappings(trigger)
  local prefix, previous = trigger, {}
  while true do
    local list = entries(maps, prefix)
    if #list == 0 then return close() end
    -- Popupen vises bare hvis neste tast ikke kommer innen DELAY.
    if popup.win or not vim.wait(DELAY, function() return vim.fn.getchar(1) ~= 0 end, 10) then
      render(prefix, list)
    end
    local ok, key = pcall(vim.fn.getcharstr)
    if not ok or key == ESC then return close() end
    if key == BS then
      if #previous == 0 then return close() end
      prefix = table.remove(previous)
    else
      local candidate = prefix .. key
      local exact, longer = maps[candidate], false
      for raw in pairs(maps) do
        if #raw > #candidate and vim.startswith(raw, candidate) then longer = true break end
      end
      if exact and not longer then
        close()
        return execute(exact)
      elseif not longer then
        return close()
      end
      table.insert(previous, prefix)
      prefix = candidate
    end
  end
end

-- <leader> må tas imot med en gang (nowait), men nowait virker bare når mappingen
-- finnes før lengre snarveier som starter likt. Bufferlokale mappinger sjekkes før
-- globale, og den sist definerte først, så den legges i hver buffer og fornyes når
-- andre kan ha lagt til egne (filtype, LSP).
local function attach(buf)
  if not api.nvim_buf_is_valid(buf) then return end
  pcall(vim.keymap.del, 'n', '<leader>', { buffer = buf })
  vim.keymap.set('n', '<leader>', function() M.trigger(vim.keycode('<leader>')) end, {
    buffer = buf, nowait = true, desc = 'Key hints',
  })
end

function M.setup()
  api.nvim_create_autocmd({ 'BufEnter', 'LspAttach' }, {
    group = api.nvim_create_augroup('KevinVimKeyhints', { clear = true }),
    callback = function(event) attach(event.buf) end,
  })
  for _, buf in ipairs(api.nvim_list_bufs()) do attach(buf) end
end

return M
