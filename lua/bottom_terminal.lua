local M = {}
local api = vim.api

local function is_editor(win)
  return api.nvim_win_get_config(win).relative == ''
    and vim.bo[api.nvim_win_get_buf(win)].buftype == ''
end

api.nvim_create_autocmd('WinLeave', {
  group = api.nvim_create_augroup('KevinVimTerminalReturn', { clear = true }),
  callback = function()
    local win = api.nvim_get_current_win()
    if is_editor(win) then vim.t.last_script_window = win end
  end,
})

local function return_to_script()
  local target = vim.t.last_script_window
  local windows = api.nvim_tabpage_list_wins(0)
  if not (vim.tbl_contains(windows, target) and is_editor(target)) then
    target = vim.iter(windows):find(is_editor)
  end
  vim.cmd.stopinsert()
  if target then
    api.nvim_set_current_win(target)
  else
    vim.cmd('aboveleft new')
  end
end

local function set_terminal_keys(buf)
  vim.keymap.set({ 't', 'n' }, '<C-g>', return_to_script, { buffer = buf, desc = 'Return to script' })
  vim.keymap.set('t', '<C-o>', [[<C-\><C-n>]], { buffer = buf, desc = 'Terminal normal mode' })
  vim.keymap.set('n', '+', '<Cmd>resize +3<CR>', { buffer = buf, desc = 'Increase terminal height' })
  vim.keymap.set('n', '-', '<Cmd>resize -3<CR>', { buffer = buf, desc = 'Decrease terminal height' })
  vim.keymap.set('n', 'q', function()
    local terminal_win = api.nvim_get_current_win()
    return_to_script()
    vim.bo[buf].bufhidden = 'wipe'
    api.nvim_win_close(terminal_win, true)
  end, { buffer = buf, desc = 'Close terminal session' })
end

api.nvim_create_autocmd('TabClosed', {
  group = api.nvim_create_augroup('KevinVimTerminalCleanup', { clear = true }),
  callback = vim.schedule_wrap(function()
    for _, buf in ipairs(api.nvim_list_bufs()) do
      local tab = vim.b[buf].bottom_terminal_tab
      if tab and not api.nvim_tabpage_is_valid(tab) then
        api.nvim_buf_delete(buf, { force = true })
      end
    end
  end),
})

local function show_panel(buf, focus)
  local win = vim.t.terminal_window
  if win and api.nvim_win_is_valid(win) and
      (api.nvim_win_get_buf(win) == vim.t.bottom_terminal or api.nvim_win_get_buf(win) == vim.t.uv_terminal) then
    local previous = api.nvim_win_get_buf(win)
    if previous == vim.t.bottom_terminal then
      vim.t.shell_height = api.nvim_win_get_height(win)
    end
    api.nvim_win_set_buf(win, buf)
    if previous ~= buf and buf ~= vim.t.uv_terminal then
      api.nvim_win_set_height(win, vim.t.shell_height or 12)
    end
    if focus then api.nvim_set_current_win(win) end
  else
    vim.t.terminal_window = api.nvim_open_win(buf, focus, { split = 'below', win = -1, height = vim.t.shell_height or 12 })
  end
end

local function new_panel_buffer()
  local buf = api.nvim_create_buf(false, true)
  vim.b[buf].bottom_terminal_tab = api.nvim_get_current_tabpage()
  vim.bo[buf].bufhidden = 'hide'
  set_terminal_keys(buf)
  return buf
end

function M.open()
  local buf = vim.t.bottom_terminal
  local fresh = not (buf and api.nvim_buf_is_valid(buf))
  if fresh then buf = new_panel_buffer() end
  show_panel(buf, true)
  if fresh then
    if vim.fn.jobstart({ vim.o.shell }, { term = true }) <= 0 then
      api.nvim_buf_delete(buf, { force = true })
      vim.notify('Could not start ' .. vim.o.shell, vim.log.levels.ERROR)
      return
    end
    vim.t.bottom_terminal = buf
    vim.bo[buf].buflisted = false
  end
  vim.cmd.startinsert()
end

local function run_command(command, snapshot)
  local cwd = vim.fn.getcwd()
  if vim.fn.executable(command[1]) == 0 then
    vim.notify('Could not find ' .. command[1], vim.log.levels.ERROR)
    return
  end
  local buf = vim.t.uv_terminal
  if not (buf and api.nvim_buf_is_valid(buf)) then
    buf = new_panel_buffer()
    vim.t.uv_terminal = buf
    api.nvim_create_autocmd('BufWipeout', { buffer = buf, once = true, callback = function()
      local job = vim.b[buf].uv_job
      if job then vim.fn.jobstop(job) end
    end })
  end
  show_panel(buf, true)
  vim.wo.wrap = true
  if vim.b[buf].uv_job then
    vim.notify('A command is already running', vim.log.levels.INFO)
    return
  end
  local tab = api.nvim_get_current_tabpage()
  local function write(first, lines)
    local win = vim.t[tab].terminal_window
    local visible = win and api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf
    local follow = visible and (first == 0 or api.nvim_win_get_cursor(win)[1] == api.nvim_buf_line_count(buf))
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, first, -1, false, lines)
    vim.bo[buf].modifiable = false
    if visible then
      local limit = math.max(1, vim.o.lines - vim.o.cmdheight - 5)
      local height = api.nvim_win_text_height(win, { max_height = limit }).all
      api.nvim_win_set_height(win, math.min(limit, math.max(3, height)))
      if follow then api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(buf), 0 }) end
    end
  end
  write(0, { '$ ' .. table.concat(command, ' '), '' })
  local temp_path
  if snapshot then
    temp_path = vim.fn.tempname() .. '.py'
    if vim.fn.writefile(snapshot, temp_path) ~= 0 then
      vim.fn.delete(temp_path)
      write(-1, { 'Could not write temporary Python script' })
      return
    end
    -- Keep imports and __file__ relative to the script being edited.
    command = { 'python3', '-c', [[
import os, sys
snapshot, __file__ = sys.argv[1:]
sys.argv = [__file__]
sys.path[0] = os.path.dirname(__file__)
with open(snapshot, encoding="utf-8") as stream:
    code = compile(stream.read(), __file__, "exec")
exec(code)
]], temp_path, command[2] }
  end
  local partial = { stdout = '', stderr = '' }
  local function output(_, lines, stream)
    if not api.nvim_buf_is_valid(buf) then return end
    lines[1] = partial[stream] .. lines[1]
    partial[stream] = table.remove(lines)
    if #lines > 0 then write(-1, lines) end
  end
  local job = vim.fn.jobstart(command, {
    cwd = cwd,
    on_stdout = output,
    on_stderr = output,
    on_exit = function(_, code)
      if temp_path then vim.fn.delete(temp_path) end
      if not api.nvim_buf_is_valid(buf) then return end
      for _, line in ipairs({ partial.stdout, partial.stderr }) do
        if line ~= '' then write(-1, { line }) end
      end
      write(-1, { '', 'Exit code: ' .. code })
      vim.b[buf].uv_job = nil
    end,
  })
  if job > 0 then
    vim.b[buf].uv_job = job
  else
    if temp_path then vim.fn.delete(temp_path) end
    write(-1, { 'Could not start ' .. command[1] })
  end
end

function M.run_uv(tool)
  run_command({ 'uv', 'run', tool })
end

function M.run_file()
  local path = api.nvim_buf_get_name(0)
  if vim.bo.buftype ~= '' or (path == '' and vim.bo.filetype ~= 'python') then
    vim.notify('Open a script file first', vim.log.levels.WARN)
    return
  end
  local command
  if vim.bo.filetype == 'python' then
    if path == '' then path = vim.fs.joinpath(vim.fn.getcwd(), 'untitled.py') end
    run_command({ 'python3', path }, api.nvim_buf_get_lines(0, 0, -1, false))
    return
  elseif vim.fn.executable(path) == 1 then
    command = { path }
  elseif vim.bo.filetype == 'lua' then
    command = { vim.v.progpath, '-l', path }
  else
    vim.notify('No runner configured for this file', vim.log.levels.WARN)
    return
  end
  vim.cmd.update()
  run_command(command)
end

return M
