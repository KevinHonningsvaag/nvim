-- Åpne filer (buffere): rekkefølge, bytting, lukking og valg med bokstav.
-- Tablinja (ui/tabline.lua) viser det denne modulen holder styr på.
local M = {}
local api = vim.api

local function is_listed(buf)
  return api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == ''
    and vim.fn.isdirectory(api.nvim_buf_get_name(buf)) == 0
end

-- Vinduer der filer vises, i motsetning til panelene (utforsker, terminal, popup).
local function is_editor(win)
  local buf = api.nvim_win_get_buf(win)
  return api.nvim_win_get_config(win).relative == ''
    and (vim.bo[buf].buftype == '' or vim.bo[buf].filetype == 'kevinvim-dashboard')
end

local function editor_window()
  local win = api.nvim_get_current_win()
  if is_editor(win) then return win end
  win = vim.t.explorer_editor
  if win and api.nvim_win_is_valid(win) and api.nvim_win_get_tabpage(win) == api.nvim_get_current_tabpage()
    and is_editor(win) then
    return win
  end
  return vim.iter(api.nvim_tabpage_list_wins(0)):find(is_editor)
end

-- Filene i tablinja, i den rekkefølgen de ble åpnet.
function M.list()
  return vim.tbl_filter(is_listed, api.nvim_list_bufs())
end

-- Fila som vises i redigeringsvinduet, også når markøren står i et panel.
function M.current()
  local buf = api.nvim_get_current_buf()
  if is_listed(buf) then return buf end
  local win = editor_window()
  return win and api.nvim_win_get_buf(win)
end

-- Vis `buf` i redigeringsvinduet (ikke i utforskeren eller terminalen).
function M.show(buf)
  if not api.nvim_buf_is_valid(buf) then return end
  local win = editor_window()
  if win then
    api.nvim_set_current_win(win)
    api.nvim_win_set_buf(win, buf)
  else
    api.nvim_open_win(buf, true, { split = 'right', win = -1 })
  end
end

-- Gå `step` filer til høyre (positiv) eller venstre (negativ), rundt i ring.
function M.cycle(step)
  local bufs, current = M.list(), M.current()
  for i, buf in ipairs(bufs) do
    if buf == current then
      return M.show(bufs[(i - 1 + step) % #bufs + 1])
    end
  end
end

-- Lukk en fil uten å endre vinduene: vinduer som viste den, får en annen fil.
function M.close(buf)
  buf = (buf == nil or buf == 0) and M.current() or buf
  if not buf or not api.nvim_buf_is_valid(buf) then return end
  if vim.bo[buf].modified then
    local name = api.nvim_buf_get_name(buf)
    name = name == '' and '[No Name]' or vim.fn.fnamemodify(name, ':~:.')
    local choice = vim.fn.confirm(('Save changes to %s?'):format(name), '&Yes\n&No\n&Cancel', 1, 'Question')
    if choice == 1 then
      local ok, err = pcall(api.nvim_buf_call, buf, function() vim.cmd.write() end)
      if not ok then
        vim.notify(err, vim.log.levels.ERROR)
        return
      end
    elseif choice ~= 2 then
      return
    end
  end

  local bufs, neighbour = M.list(), nil
  for i, other in ipairs(bufs) do
    if other == buf then neighbour = bufs[i - 1] or bufs[i + 1] end
  end
  local empty
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local alternate = api.nvim_win_call(win, function() return vim.fn.bufnr('#') end)
    local target = alternate > 0 and alternate ~= buf and is_listed(alternate) and alternate or neighbour
    if not target then
      empty = empty or api.nvim_create_buf(true, false)
      target = empty
    end
    api.nvim_win_set_buf(win, target)
  end
  if api.nvim_buf_is_valid(buf) then
    local ok, err = pcall(vim.cmd.bdelete, { args = { buf }, bang = true })
    if not ok then vim.notify(err, vim.log.levels.ERROR) end
  end
end

-- Mens du velger fil med bokstav: { [buf] = 'a', ... }. Tablinja viser bokstavene.
M.labels = nil
local letters = 'asdfjklghqwertyuiopzxcvbnm'

function M.pick()
  local labels = {}
  for i, buf in ipairs(M.list()) do
    if i > #letters then break end
    labels[buf] = letters:sub(i, i)
  end
  if not next(labels) then return end
  local shown = vim.o.showtabline
  M.labels, vim.o.showtabline = labels, 2
  vim.cmd.redrawtabline()
  local ok, key = pcall(vim.fn.getcharstr)
  M.labels, vim.o.showtabline = nil, shown
  vim.cmd.redrawtabline()
  if not ok then return end
  for buf, letter in pairs(labels) do
    if letter == key then return M.show(buf) end
  end
end

return M
