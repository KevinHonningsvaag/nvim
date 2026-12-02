local M = {}
local api = vim.api
local icon_namespace = api.nvim_create_namespace('FileExplorerIcons')
local rust = require('rust')

local function setup_buffer(buf, start_dir)
  local devicons = require('nvim-web-devicons')
  local dir = start_dir
  local entries = {}
  local show_hidden = false
  local marked = {}
  local move_paths
  local range_row
  local repeat_row, repeat_time, repeat_count
  local function update_title(win)
    local title = vim.fn.fnamemodify(dir, ':~')
    if range_row then
      title = title .. '  |  Marking [Esc: finish]  ' .. vim.tbl_count(marked) .. ' marked'
    elseif move_paths then
      local label = #move_paths == 1 and vim.fs.basename(move_paths[1]) or (#move_paths .. ' files')
      title = title .. '  |  Move ' .. label .. '  [m: here, Esc: cancel]'
    elseif next(marked) then
      title = title .. '  |  ' .. vim.tbl_count(marked) .. ' marked'
    end
    vim.wo[win].winbar = ' ' .. vim.fn.strtrans(title):gsub('%%', '%%%%')
  end
  local function selected()
    return entries[api.nvim_win_get_cursor(0)[1]]
  end

  local function decorate(win)
    api.nvim_buf_clear_namespace(buf, icon_namespace, 0, -1)
    for index, entry in ipairs(entries) do
      local icon, highlight = '', 'Directory'
      if not entry.directory then
        icon, highlight = devicons.get_icon(entry.name, nil, { default = true, strict = true })
      end
      local prefix = { { icon .. ' ', highlight } }
      if marked[entry.path] then table.insert(prefix, 1, { '✓ ', 'DiagnosticOk' }) end
      api.nvim_buf_set_extmark(buf, icon_namespace, index - 1, 0, {
        virt_text = prefix,
        virt_text_pos = 'inline',
      })
    end
    update_title(win)
  end

  local function show(path, focus_name)
    local win = vim.fn.bufwinid(buf)
    if win < 0 then return false end
    local listing, err = rust.request_sync('list_dir', { path })
    if not listing then
      vim.notify(('Cannot read %s: %s'):format(path, err), vim.log.levels.ERROR)
      return false
    end
    if path == dir and not focus_name then
      local current = entries[api.nvim_win_get_cursor(win)[1]]
      focus_name = current and current.name
    end
    range_row, repeat_row = nil, nil
    dir = path
    vim.b[buf].explorer_dir = path
    entries = {}
    local lines, row = {}, 1
    for kind, name in listing:gmatch('([df])([^%z]+)%z') do
      if show_hidden or name:sub(1, 1) ~= '.' then
        local directory = kind == 'd'
        entries[#entries + 1] = { path = vim.fs.joinpath(dir, name), name = name, directory = directory }
        lines[#lines + 1] = vim.fn.strtrans(name) .. (directory and '/' or '')
        if name == focus_name then row = #entries end
      end
    end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, #lines > 0 and lines or { '(empty)' })
    vim.bo[buf].modifiable = false
    decorate(win)
    api.nvim_win_set_cursor(win, { row, 0 })
    return true
  end

  local function open(command)
    local entry = selected()
    if not entry then return end
    if entry.directory then show(entry.path); return end
    local target = vim.t.explorer_editor
    local tab = api.nvim_get_current_tabpage()
    local function editor(win)
      return win and api.nvim_win_is_valid(win) and api.nvim_win_get_tabpage(win) == tab
        and api.nvim_win_get_config(win).relative == '' and api.nvim_win_get_buf(win) ~= buf
        and vim.bo[api.nvim_win_get_buf(win)].buftype ~= 'terminal'
    end
    if not editor(target) then target = vim.iter(api.nvim_tabpage_list_wins(tab)):find(editor) end
    if target then api.nvim_set_current_win(target) else vim.cmd('rightbelow vnew') end
    vim.cmd[command](vim.fn.fnameescape(entry.path))
  end

  local function map(key, fn, desc)
    vim.keymap.set('n', key, fn, { buffer = buf, nowait = true, desc = desc })
  end
  map('l', function()
    local entry = selected()
    if entry and entry.directory then show(entry.path) end
  end, 'Enter directory')
  map('h', function()
    local parent = vim.fs.dirname(dir)
    if parent == dir then return end
    local name = vim.fs.basename(dir)
    if name:sub(1, 1) == '.' then show_hidden = true end
    show(parent, name)
  end, 'Parent directory')
  map('<CR>', function() open('edit') end, 'Open')
  map('s', function() open('vsplit') end, 'Open in vertical split')
  map('S', function() open('split') end, 'Open in split')
  map('t', function() open('tabedit') end, 'Open in tab')
  map('g', function()
    local entry = selected()
    local path = entry and entry.directory and entry.path or dir
    if show(path) then vim.cmd.cd(vim.fn.fnameescape(path)) end
  end, 'Set working directory')
  map('H', function() show_hidden = not show_hidden; show(dir) end, 'Toggle hidden files')
  local function refresh() show(dir) end
  map('R', refresh, 'Refresh')
  map('q', function() api.nvim_win_hide(0) end, 'Close file explorer')

  local actions = require('ui.file_actions')
  map('a', function()
    actions.create(dir, false, refresh)
  end, 'Add file or directory (end with /)')
  map('A', function()
    actions.create(dir, true, refresh)
  end, 'Add directory')
  map('r', function()
    local entry = selected()
    if entry then actions.prompt_transfer('move', entry.path, refresh) end
  end, 'Rename')
  local function target_paths()
    if next(marked) then return vim.fn.sort(vim.tbl_keys(marked)) end
    local entry = selected()
    return entry and { entry.path } or {}
  end
  local function mark_through_cursor()
    local row = api.nvim_win_get_cursor(0)[1]
    for i = math.min(range_row, row), math.max(range_row, row) do
      local entry = entries[i]
      if entry and not entry.directory then marked[entry.path] = true end
    end
    range_row = row
    decorate(0)
  end
  local function start_range()
    move_paths = nil
    range_row = api.nvim_win_get_cursor(0)[1]
    mark_through_cursor()
  end
  api.nvim_create_autocmd('CursorMoved', { buffer = buf, callback = function()
    repeat_row = nil
    if range_row and range_row ~= api.nvim_win_get_cursor(0)[1] then mark_through_cursor() end
  end })
  -- Terminal input represents a held letter as repeated presses. Keep a double
  -- tap as two individual toggles; a run of repeats starts continuous marking.
  map('v', function()
    if range_row then return end
    local row = api.nvim_win_get_cursor(0)[1]
    local now = vim.uv.now()
    if repeat_row == row and now - repeat_time < 1000 then
      repeat_count = repeat_count + 1
    else
      repeat_count = 1
    end
    repeat_row, repeat_time = row, now
    if repeat_count >= 3 then start_range(); return end
    local entry = selected()
    if not entry or entry.directory then return end
    move_paths = nil
    marked[entry.path] = not marked[entry.path] or nil
    decorate(0)
  end, 'Toggle file mark; hold to mark while navigating')
  map('V', start_range, 'Mark while navigating')
  local function finish_range()
    if range_row then mark_through_cursor() end
    range_row, repeat_row = nil, nil
  end
  map('d', function()
    finish_range()
    local paths = target_paths()
    if #paths == 0 then return end
    actions.remove(paths, next(marked) ~= nil, function(path)
      marked[path] = nil
      move_paths = nil
    end)
    refresh()
  end, 'Delete selected files')
  map('c', function()
    local entry = selected()
    if entry then actions.prompt_transfer('copy', entry.path, refresh) end
  end, 'Copy')
  map('<Esc>', function()
    if range_row then finish_range() elseif move_paths then move_paths = nil else marked = {} end
    repeat_row = nil
    decorate(0)
  end, 'Cancel move or clear marks')
  map('m', function()
    finish_range()
    if not move_paths then
      local paths = target_paths()
      if #paths == 0 then return end
      if not next(marked) and selected().directory then
        actions.prompt_transfer('move', paths[1], refresh)
      else
        move_paths = paths
        update_title(0)
      end
      return
    end

    local destinations = {}
    for _, source_path in ipairs(move_paths) do
      local stat = vim.uv.fs_lstat(source_path)
      if not stat or stat.type == 'directory' then
        vim.notify('Source file unavailable: ' .. source_path, vim.log.levels.WARN)
        return
      end
      local destination = vim.fs.joinpath(dir, vim.fs.basename(source_path))
      if destinations[destination] or vim.uv.fs_lstat(destination) then
        vim.notify('Conflicting destination: ' .. destination, vim.log.levels.WARN)
        return
      end
      destinations[destination] = true
    end

    local paths = move_paths
    local remaining = {}
    for i, path in ipairs(paths) do
      local destination = vim.fs.joinpath(dir, vim.fs.basename(path))
      if not actions.transfer('move', path, destination) then
        remaining = vim.list_slice(paths, i)
        break
      end
      marked[path] = nil
    end
    move_paths = #remaining > 0 and remaining or nil
    show(dir, vim.fs.basename(paths[1]))
  end, 'Move selected files here')
  local clipboard
  for key, action in pairs({ y = 'copy', x = 'move' }) do
    map(key, function()
      finish_range()
      local paths = target_paths()
      if #paths == 0 then return end
      clipboard = { action = action, paths = paths }
      local label = #paths == 1 and vim.fs.basename(paths[1]) or (#paths .. ' files')
      vim.notify((action == 'copy' and 'Copied ' or 'Cut ') .. label .. ' to clipboard')
    end, action .. ' selected files to clipboard')
  end
  map('<C-r>', function() clipboard = nil end, 'Clear clipboard')
  map('p', function()
    if not clipboard then return end
    local item = clipboard
    local entry = selected()
    local target_dir = entry and entry.directory and entry.path or dir

    -- Validate every path up front so a conflict doesn't leave a half-finished paste.
    local destinations = {}
    for _, source_path in ipairs(item.paths) do
      if not vim.uv.fs_lstat(source_path) then
        vim.notify('Source no longer exists: ' .. source_path, vim.log.levels.WARN)
        return
      end
      local destination = vim.fs.joinpath(target_dir, vim.fs.basename(source_path))
      if destinations[destination] or vim.uv.fs_lstat(destination) then
        vim.notify('Conflicting destination: ' .. destination, vim.log.levels.WARN)
        return
      end
      destinations[destination] = true
    end

    local remaining = {}
    for i, path in ipairs(item.paths) do
      local destination = vim.fs.joinpath(target_dir, vim.fs.basename(path))
      if not actions.transfer(item.action, path, destination) then
        remaining = vim.list_slice(item.paths, i)
        break
      end
      marked[path] = nil
    end
    if item.action == 'move' and clipboard == item then
      item.paths = remaining
      if #remaining == 0 then clipboard = nil end
    end
    refresh()
  end, 'Paste')
  return show
end

local views = {}
function M.open(dir, focus)
  local buf = vim.t.left_panel_files
  if not buf or not api.nvim_buf_is_valid(buf) then
    buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'hide'
    vim.bo[buf].filetype = 'file-explorer'
    vim.t.left_panel_files = buf
    views[buf] = setup_buffer(buf, dir or vim.fn.getcwd())
    local tab = api.nvim_get_current_tabpage()
    local group = api.nvim_create_augroup('FileExplorer' .. buf, {})
    api.nvim_create_autocmd('TabClosed', { group = group, callback = vim.schedule_wrap(function()
      if not api.nvim_tabpage_is_valid(tab) and api.nvim_buf_is_valid(buf) then
        api.nvim_buf_delete(buf, { force = true })
      end
    end) })
    api.nvim_create_autocmd('BufWipeout', { buffer = buf, once = true, callback = function()
      views[buf] = nil
      api.nvim_del_augroup_by_id(group)
    end })
  end
  local win = vim.fn.bufwinid(buf)
  local current = api.nvim_get_current_win()
  if vim.bo.buftype == '' or vim.bo.filetype == 'kevinvim-dashboard' then vim.t.explorer_editor = current end
  if win == -1 then
    win = api.nvim_open_win(buf, focus, { split = 'left', win = -1, width = 40 })
  elseif focus then
    api.nvim_set_current_win(win)
  end
  local wo = vim.wo[win]
  wo.winfixwidth, wo.number, wo.relativenumber, wo.wrap = true, false, false, false
  wo.signcolumn, wo.cursorline = 'no', true
  views[buf](dir or vim.b[buf].explorer_dir or vim.fn.getcwd())
end

function M.setup()
  vim.g.loaded_netrwPlugin = 1
  api.nvim_create_autocmd('BufEnter', {
    group = api.nvim_create_augroup('FileExplorerDirectories', { clear = true }),
    callback = function(event)
      if vim.bo[event.buf].buftype ~= '' or vim.fn.isdirectory(event.file) == 0 then return end
      local path = vim.fs.normalize(vim.fn.fnamemodify(event.file, ':p'))
      local win = api.nvim_get_current_win()
      vim.schedule(function()
        if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= event.buf then return end
        api.nvim_win_call(win, function() vim.cmd.enew() end)
        api.nvim_set_current_win(win)
        require('ui.left_panel').files(path)
      end)
    end,
  })
end

return M
