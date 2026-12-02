-- Search picker with three modes: directories, files and file content.
-- Matching happens in the Rust helper (rust/src/search.rs); this module is the UI.
--
--   require('ui.search').open('files' | 'dirs' | 'content')
--   require('ui.search').open_in_file()  -- content search in the current file only
--
-- In the prompt: <Tab>/<S-Tab> switch mode (the query is kept), <C-n>/<C-p> or
-- arrows move, <CR> opens (<C-v> vsplit, <C-s> split, <C-t> tab), <C-a> includes
-- hidden and ignored files, <C-r> toggles regex for content, <C-d>/<C-u> scroll
-- the preview, <Esc> closes.
--
-- Files/dirs show the best LIMIT fuzzy matches. Content search streams every hit
-- (the Rust side caps it at 100 000 lines) and the list grows while it runs.
local M = {}
local api = vim.api
local rust = require('rust')
local ns = api.nvim_create_namespace('KevinSearch')
local list_ns = api.nvim_create_namespace('KevinSearchList')
local LIMIT = 500
local PREVIEW_BYTES = 512 * 1024
local MODES = { 'dirs', 'files', 'content' }
local LABELS = { dirs = 'Directories', files = 'Files', content = 'Content' }
local generation = 0
local current

local function set_highlights()
  api.nvim_set_hl(0, 'KevinSearchMatch', { link = 'Special', default = true })
  api.nvim_set_hl(0, 'KevinSearchLocation', { link = 'Comment', default = true })
  api.nvim_set_hl(0, 'KevinSearchMode', { link = 'FloatTitle', default = true })
  api.nvim_set_hl(0, 'KevinSearchModeActive', { link = 'PmenuSel', default = true })
  api.nvim_set_hl(0, 'KevinSearchFlag', { link = 'DiagnosticWarn', default = true })
end
set_highlights()
api.nvim_create_autocmd('ColorScheme', {
  group = api.nvim_create_augroup('KevinSearchHighlights', { clear = true }),
  callback = set_highlights,
})

-- Highlights for the result list are drawn only for lines on screen, so a list
-- with tens of thousands of hits costs no more to show than a short one.
local function decorate(s, buf, row)
  local function hl(start, finish, group)
    if finish > start then
      api.nvim_buf_set_extmark(buf, list_ns, row, start, { end_col = finish, hl_group = group, ephemeral = true })
    end
  end
  if s.message then
    hl(0, #s.message, s.message_hl)
    return
  end
  local item = s.items[row + 1]
  if not item then return end
  local length = #item.display
  hl(0, item.offset - 1, item.icon_hl)
  if s.items_mode == 'content' then
    hl(item.offset, item.text_start, 'KevinSearchLocation')
    for _, range in ipairs(item.ranges) do
      local start = item.text_start + range[1] - item.skip
      if start < length then hl(start, math.min(item.text_start + range[2] - item.skip, length), 'KevinSearchMatch') end
    end
  else
    for _, range in ipairs(item.ranges) do hl(item.offset + range[1], item.offset + range[2], 'KevinSearchMatch') end
  end
end

api.nvim_set_decoration_provider(list_ns, {
  on_win = function(_, _, buf) return current ~= nil and buf == current.list_buf end,
  on_line = function(_, _, buf, row) if current then decorate(current, buf, row) end end,
})

local function layout()
  local columns, lines = vim.o.columns, vim.o.lines - vim.o.cmdheight
  local width = math.max(20, math.min(columns - 2, math.floor(columns * 0.85)))
  local height = math.max(8, math.min(lines - 2, math.floor(lines * 0.8)))
  local row = math.floor((lines - height) / 2)
  local col = math.floor((columns - width) / 2)
  local body = math.max(1, height - 5)
  local preview = width >= 80
  local list_width = preview and math.floor(width * 0.45) - 2 or width - 2
  return {
    prompt = { relative = 'editor', row = row, col = col, width = width - 2, height = 1 },
    list = { relative = 'editor', row = row + 3, col = col, width = list_width, height = body },
    preview = preview and {
      relative = 'editor', row = row + 3, col = col + list_width + 2, width = width - list_width - 4, height = body,
    } or nil,
  }
end

local function scratch(filetype)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  if filetype then vim.bo[buf].filetype = filetype end
  return buf
end

local function decorate_prompt(s)
  local title = { { ' ', 'FloatBorder' } }
  local hints
  if s.only then
    title[#title + 1] = { ' In ' .. vim.fn.strtrans(s.only) .. ' ', 'KevinSearchModeActive' }
    hints = ' <C-r> regex  <Esc> close '
  else
    for _, mode in ipairs(MODES) do
      title[#title + 1] = { ' ' .. LABELS[mode] .. ' ', mode == s.mode and 'KevinSearchModeActive' or 'KevinSearchMode' }
    end
    if s.show_all then title[#title + 1] = { ' all files ', 'KevinSearchFlag' } end
    hints = ' <Tab> mode  <C-a> all files  ' .. (s.mode == 'content' and '<C-r> regex  ' or '') .. '<Esc> close '
  end
  if s.regex and s.mode == 'content' then title[#title + 1] = { ' regex ', 'KevinSearchFlag' } end
  title[#title + 1] = { ' ', 'FloatBorder' }
  api.nvim_win_set_config(s.prompt_win, {
    title = title, title_pos = 'left', footer = { { hints, 'KevinSearchLocation' } }, footer_pos = 'right',
  })
end

local function editor_window(origin)
  local tab = api.nvim_get_current_tabpage()
  local function usable(win)
    if not (win and api.nvim_win_is_valid(win) and api.nvim_win_get_tabpage(win) == tab) then return false end
    if api.nvim_win_get_config(win).relative ~= '' then return false end
    local buf = api.nvim_win_get_buf(win)
    local filetype = vim.bo[buf].filetype
    return vim.bo[buf].buftype == '' or filetype == 'kevinvim-dashboard' or filetype == 'snacks_dashboard'
  end
  if usable(origin) then return origin end
  return vim.iter(api.nvim_tabpage_list_wins(tab)):find(usable)
end

local function read_preview(path)
  local file = io.open(path, 'rb')
  if not file then return { '(cannot read file)' } end
  local data = file:read(PREVIEW_BYTES) or ''
  file:close()
  if data:sub(1, 8192):find('\0', 1, true) then return { '(binary file)' }, true end
  return vim.split(data, '\r?\n')
end

local function show_preview(s)
  if not (s.preview_win and api.nvim_win_is_valid(s.preview_win)) then return end
  local item = s.items[s.selected]
  local buf = scratch()
  local lines, title, filetype, binary = {}, ' Preview ', nil, false
  if item then
    local path = vim.fs.joinpath(s.root, item.path)
    title = ' ' .. vim.fn.strtrans(item.path) .. ' '
    if s.items_mode == 'dirs' then
      local listing, err = rust.request_sync('list_dir', { path }, 1000)
      for kind, name in (listing or ''):gmatch('([df])([^%z]+)%z') do
        lines[#lines + 1] = vim.fn.strtrans(name) .. (kind == 'd' and '/' or '')
      end
      if not listing then lines = { err } elseif #lines == 0 then lines = { '(empty)' } end
    else
      lines, binary = read_preview(path)
      if not binary then filetype = vim.filetype.match({ filename = path, contents = lines }) end
    end
  end
  pcall(api.nvim_buf_set_lines, buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  api.nvim_win_set_buf(s.preview_win, buf)
  api.nvim_win_set_config(s.preview_win, { title = title, title_pos = 'center' })
  local wo = vim.wo[s.preview_win]
  wo.number, wo.wrap, wo.cursorline = s.items_mode ~= 'dirs', false, item and item.line ~= nil or false

  if s.items_mode == 'dirs' then
    for i, line in ipairs(lines) do
      if line:sub(-1) == '/' then api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #line, hl_group = 'Directory' }) end
    end
  elseif filetype then
    local lang = vim.treesitter.language.get_lang(filetype)
    if not (lang and pcall(vim.treesitter.start, buf, lang)) then vim.bo[buf].syntax = filetype end
  end

  if item and item.line then
    local row = math.min(item.line, #lines)
    local text = lines[row] or ''
    for _, range in ipairs(item.ranges) do
      if range[1] < #text then
        api.nvim_buf_set_extmark(buf, ns, row - 1, range[1], {
          end_col = math.min(range[2], #text), hl_group = 'KevinSearchMatch', priority = 200,
        })
      end
    end
    api.nvim_win_set_cursor(s.preview_win, { row, item.ranges[1] and math.min(item.ranges[1][1], #text) or 0 })
    api.nvim_win_call(s.preview_win, function() vim.cmd('normal! zz') end)
  else
    api.nvim_win_set_cursor(s.preview_win, { 1, 0 })
  end
end

local function select(s, index)
  if #s.items == 0 then
    s.selected = 1
  else
    s.selected = (index - 1) % #s.items + 1
    api.nvim_win_set_cursor(s.list_win, { s.selected, 0 })
  end
  show_preview(s)
end

-- Turn "part" or final payload fields into list items, from fields[first] on.
-- In single-file search the path is the same on every line, so only the line number is shown.
local function parse_records(mode, fields, first, single_file)
  local devicons = require('nvim-web-devicons')
  local items = {}
  local step = mode == 'content' and 5 or 2
  for i = first, #fields - step, step do
    local ranges = {}
    for a, b in fields[i + step - 1]:gmatch('(%d+)-(%d+)') do ranges[#ranges + 1] = { tonumber(a), tonumber(b) } end
    local path = fields[i]
    local icon, icon_hl = '', 'Directory'
    if mode ~= 'dirs' then icon, icon_hl = devicons.get_icon(vim.fs.basename(path), nil, { default = true }) end
    local shown = path:gsub('\n', ' ')
    local item = { path = path, ranges = ranges, icon_hl = icon_hl, offset = #icon + 1 }
    if mode == 'content' then
      item.line, item.skip, item.text = tonumber(fields[i + 1]), tonumber(fields[i + 2]), fields[i + 3]
      local prefix = ('%s %s:%d: '):format(icon, shown, item.line)
      if single_file then
        prefix, item.offset = ('%5d: '):format(item.line), 0
      end
      item.text_start = #prefix
      item.display = prefix .. item.text
    else
      item.display = icon .. ' ' .. shown .. (mode == 'dirs' and '/' or '')
    end
    items[#items + 1] = item
  end
  return items
end

local function set_list(s, lines, start)
  local buf = s.list_buf
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, start or 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

local function update_footer(s)
  local count
  if s.items_mode ~= 'content' then
    count = ('%d / %d %s'):format(s.total, s.searched, s.items_mode == 'dirs' and 'directories' or 'files')
  elseif s.searching then
    count = ('%d matches, searching…'):format(#s.items)
  elseif s.only then
    count = ('%d%s matches'):format(#s.items, s.truncated and '+' or '')
  else
    count = ('%d%s matches in %d files'):format(#s.items, s.truncated and '+' or '', s.searched)
  end
  api.nvim_win_set_config(s.list_win, {
    title = ' ' .. vim.fn.fnamemodify(s.root, ':~') .. ' ', title_pos = 'left',
    footer = ' ' .. count .. ' ', footer_pos = 'right',
  })
end

local function reset(s, mode, query)
  s.items, s.items_mode, s.query, s.selected = {}, mode, query, 1
  s.message, s.error, s.searching, s.total, s.searched, s.truncated = nil, nil, true, 0, 0, false
  set_list(s, {})
  vim.wo[s.list_win].cursorline = false
end

local function append(s, items)
  if #items == 0 then return end
  local start = #s.items
  local lines = {}
  for i, item in ipairs(items) do
    s.items[start + i] = item
    lines[i] = item.display
  end
  set_list(s, lines, start)
  if start == 0 then
    vim.wo[s.list_win].cursorline = true
    select(s, 1)
  end
end

local function finish(s)
  s.searching = false
  if s.error then
    s.message, s.message_hl = (s.error:gsub('\n', ' ')), 'ErrorMsg'
  elseif #s.items == 0 then
    s.message = 'No matches'
    if s.items_mode == 'content' and s.query == '' then
      s.message = s.only and ('Type to search in ' .. vim.fn.strtrans(s.only)) or 'Type to search file contents'
    end
    s.message_hl = 'Comment'
  end
  if s.message then
    set_list(s, { s.message })
    show_preview(s)
  end
  update_footer(s)
end

local function update(s)
  rust.cancel(s.request)
  local query = api.nvim_buf_get_lines(s.prompt_buf, 0, 1, false)[1] or ''
  local mode = s.mode
  -- The old results stay on screen until the new search has something to show.
  local started = false
  local function begin()
    if not started then
      started = true
      reset(s, mode, query)
    end
  end
  local id
  id = rust.request('search', {
    mode, s.root, s.show_all and '1' or '0', tostring(s.generation), query, s.regex and '1' or '0', tostring(LIMIT),
    s.only or '',
  }, function(err, payload)
    if current ~= s or s.request ~= id then return end
    s.request = nil
    begin()
    if err then
      s.error = err
    else
      local fields = vim.split(payload, '\0', { plain = true })
      s.total, s.truncated, s.searched = tonumber(fields[1]) or 0, fields[2] == '1', tonumber(fields[3]) or 0
      append(s, parse_records(mode, fields, 4, s.only ~= nil))
    end
    finish(s)
  end, function(payload)
    if current ~= s or s.request ~= id then return end
    begin()
    append(s, parse_records(mode, vim.split(payload, '\0', { plain = true }), 1, s.only ~= nil))
    update_footer(s)
  end)
  s.request = id
end

function M.close(restore_focus)
  local s = current
  if not s then return end
  current = nil
  rust.cancel(s.request)
  s.timer:stop()
  s.timer:close()
  pcall(api.nvim_del_augroup_by_id, s.group)
  for _, win in ipairs({ s.prompt_win, s.list_win, s.preview_win }) do
    if win and api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
  end
  vim.cmd.stopinsert()
  if restore_focus ~= false and api.nvim_win_is_valid(s.origin) then api.nvim_set_current_win(s.origin) end
end

local function accept(command)
  local s = current
  local item = s and s.items[s.selected]
  if not item then return end
  local mode = s.items_mode
  local path = vim.fs.joinpath(s.root, item.path)
  M.close()
  if mode == 'dirs' then
    require('ui.left_panel').files(path)
    return
  end
  local win = editor_window(s.origin)
  if win then
    api.nvim_set_current_win(win)
  elseif command ~= 'tabedit' then
    vim.cmd('rightbelow vnew')
    command = 'edit'
  end
  vim.cmd[command](vim.fn.fnameescape(path))
  if item.line then
    pcall(api.nvim_win_set_cursor, 0, { item.line, item.ranges[1] and item.ranges[1][1] or 0 })
    vim.cmd('normal! zz')
  end
end

-- `file` (absolute path) limits the search to that one file, in content mode.
function M.open(mode, file)
  M.close()
  generation = generation + 1
  if file then mode = 'content' end
  local s = {
    mode = mode or 'files', root = file and vim.fs.dirname(file) or vim.fn.getcwd(),
    only = file and vim.fs.basename(file), show_all = false, regex = false, generation = generation,
    origin = api.nvim_get_current_win(), items = {}, items_mode = mode or 'files', selected = 1, query = '',
    total = 0, searched = 0, timer = vim.uv.new_timer(),
  }
  current = s
  local config = layout()
  local float = { border = 'rounded', style = 'minimal' }

  s.prompt_buf = scratch('kevinsearch-prompt')
  vim.b[s.prompt_buf].completion = false
  s.prompt_win = api.nvim_open_win(s.prompt_buf, true, vim.tbl_extend('force', config.prompt, float))
  vim.wo[s.prompt_win].wrap = false
  api.nvim_buf_set_extmark(s.prompt_buf, ns, 0, 0, {
    virt_text = { { '❯ ', 'Special' } }, virt_text_pos = 'inline', right_gravity = false,
  })

  s.list_buf = scratch()
  s.list_win = api.nvim_open_win(s.list_buf, false, vim.tbl_extend('force', config.list, float, { focusable = false }))
  vim.wo[s.list_win].wrap = false
  vim.wo[s.list_win].winhighlight = 'CursorLine:Visual'
  if config.preview then
    s.preview_win = api.nvim_open_win(scratch(), false, vim.tbl_extend('force', config.preview, float, { focusable = false }))
  end
  decorate_prompt(s)

  local function map(lhs, fn, modes)
    vim.keymap.set(modes or { 'i', 'n' }, lhs, fn, { buffer = s.prompt_buf, nowait = true })
  end
  local function move(step) return function() select(s, s.selected + step) end end
  local function switch(step)
    return function()
      local index = 1
      for i, m in ipairs(MODES) do if m == s.mode then index = i end end
      s.mode = MODES[(index - 1 + step) % #MODES + 1]
      decorate_prompt(s)
      update(s)
    end
  end
  local function scroll(keys)
    return function()
      if s.preview_win then
        api.nvim_win_call(s.preview_win, function() vim.cmd('normal! ' .. vim.keycode(keys)) end)
      end
    end
  end
  map('<CR>', function() accept('edit') end)
  map('<C-v>', function() accept('vsplit') end)
  map('<C-s>', function() accept('split') end)
  map('<C-t>', function() accept('tabedit') end)
  map('<Esc>', M.close)
  map('<C-c>', M.close)
  map('q', M.close, 'n')
  for _, key in ipairs({ '<C-n>', '<Down>', '<C-j>' }) do map(key, move(1)) end
  for _, key in ipairs({ '<C-p>', '<Up>', '<C-k>' }) do map(key, move(-1)) end
  map('<C-d>', scroll('<C-d>'))
  map('<C-u>', scroll('<C-u>'))
  -- Mode switching and "all files" make no sense when searching one file.
  if not s.only then
    map('<Tab>', switch(1))
    map('<S-Tab>', switch(-1))
    map('<C-a>', function()
      s.show_all = not s.show_all
      generation = generation + 1
      s.generation = generation
      decorate_prompt(s)
      update(s)
    end)
  end
  map('<C-r>', function()
    s.regex = not s.regex
    decorate_prompt(s)
    if s.mode == 'content' then update(s) end
  end)

  s.group = api.nvim_create_augroup('KevinSearch', { clear = true })
  api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = s.group, buffer = s.prompt_buf,
    callback = function()
      -- Short debounce: fast typing sends one search instead of one per key.
      s.timer:stop()
      s.timer:start(20, 0, vim.schedule_wrap(function() if current == s then update(s) end end))
    end,
  })
  api.nvim_create_autocmd('WinLeave', {
    group = s.group, buffer = s.prompt_buf,
    callback = function() vim.schedule(function() if current == s then M.close(false) end end) end,
  })
  api.nvim_create_autocmd('VimResized', {
    group = s.group,
    callback = function()
      local new = layout()
      api.nvim_win_set_config(s.prompt_win, new.prompt)
      api.nvim_win_set_config(s.list_win, new.list)
      if s.preview_win and new.preview then api.nvim_win_set_config(s.preview_win, new.preview) end
    end,
  })

  vim.cmd.startinsert()
  update(s)
end

-- Searches the file as it is on disk, so unsaved changes are not included.
function M.open_in_file()
  local buf = api.nvim_get_current_buf()
  local file = api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= '' or file == '' or vim.fn.filereadable(file) == 0 then
    vim.notify('Open a saved file to search in it', vim.log.levels.WARN)
    return
  end
  if vim.bo[buf].modified then
    vim.notify('Unsaved changes are not searched (save with <leader>w)', vim.log.levels.INFO)
  end
  M.open('content', vim.fs.normalize(vim.fn.fnamemodify(file, ':p')))
end

return M
