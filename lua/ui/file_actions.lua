local M = {}
local uv = vim.uv
local api = vim.api

local function warn(message)
  vim.notify(message, vim.log.levels.WARN)
end

local function run(operation, on_done)
  local ok, err = pcall(operation)
  if not ok then warn(tostring(err)) elseif on_done then on_done() end
  return ok
end

local function prompt_path(root, prompt, default, callback)
  vim.ui.input({ prompt = prompt, default = default }, function(value)
    if not value or value == '' then return end
    local path = value:sub(1, 1) == '/' and value or vim.fs.joinpath(root, value)
    callback(vim.fs.normalize(path, { expand_env = false }), value:sub(-1) == '/')
  end)
end

function M.create(dir, directory, refresh)
  local prompt = directory and 'New directory: ' or 'New file (end with / for a directory): '
  prompt_path(dir, prompt, '', function(path, trailing_slash)
    run(function()
      vim.fn.mkdir(vim.fs.dirname(path), 'p')
      if directory or trailing_slash then
        assert(uv.fs_mkdir(path, 493))
      else
        local fd = assert(uv.fs_open(path, 'wx', 420))
        assert(uv.fs_close(fd))
      end
    end, refresh)
  end)
end

local function affected_buffers(path)
  local buffers = {}
  local parent = uv.fs_realpath(vim.fs.dirname(path))
  if parent then path = vim.fs.joinpath(parent, vim.fs.basename(path)) end
  for _, buf in ipairs(api.nvim_list_bufs()) do
    local name = api.nvim_buf_get_name(buf)
    if vim.bo[buf].buftype == '' and (name == path or vim.startswith(name, path .. '/')) then
      buffers[buf] = name:sub(#path + 1)
    end
  end
  return buffers
end

function M.remove(paths, files_only, on_removed)
  local subject = #paths == 1 and vim.fn.strtrans(paths[1]) or (#paths .. ' marked files')
  local question = 'Do you want to delete ' .. subject .. '? [y/n]'
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  api.nvim_buf_set_lines(buf, 0, -1, false, { question })
  local length = vim.fn.strdisplaywidth(question)
  local width = math.min(length, math.max(1, vim.o.columns - 4))
  local win = api.nvim_open_win(buf, false, {
    relative = 'editor', anchor = 'NW', row = 1, col = math.floor((vim.o.columns - width - 2) / 2),
    width = width, height = math.min(math.ceil(length / width), math.max(1, vim.o.lines - 4)),
    style = 'minimal', border = 'rounded', focusable = false,
  })
  vim.wo[win].wrap = true
  vim.cmd.redraw()
  local ok, key = pcall(vim.fn.getcharstr)
  api.nvim_win_close(win, true)
  if not ok or key:lower() ~= 'y' then return end
  run(function()
    local buffers = {}
    for _, path in ipairs(paths) do
      local stat = assert(uv.fs_lstat(path))
      if files_only and stat.type == 'directory' then error('Expected a file: ' .. path) end
      buffers[path] = affected_buffers(path)
      for buf in pairs(buffers[path]) do
        if vim.bo[buf].modified then error('Save or discard changes before deleting ' .. api.nvim_buf_get_name(buf)) end
      end
    end
    for _, path in ipairs(paths) do
      vim.fs.rm(path, { recursive = not files_only })
      on_removed(path)
      for buf in pairs(buffers[path]) do api.nvim_buf_delete(buf, {}) end
    end
  end)
end

function M.transfer(action, source, destination, refresh)
  if uv.fs_lstat(destination) then
    warn('Already exists: ' .. destination)
    return
  end
  return run(function()
    local stat = assert(uv.fs_lstat(source))
    local parent = vim.fs.dirname(destination)
    if stat.type == 'directory' then
      -- Check existing ancestors before creating any missing destination folders.
      local real_source = assert(uv.fs_realpath(source))
      for ancestor in vim.fs.parents(destination) do
        local resolved = uv.fs_realpath(ancestor)
        if resolved then
          if resolved == real_source or vim.startswith(resolved, real_source .. '/') then
            error('Destination is inside ' .. source)
          end
          break
        end
      end
    end
    vim.fn.mkdir(parent, 'p')
    if action == 'copy' then
      -- Stage the copy so an interrupted or failed copy never exposes a partial destination.
      local stage = assert(uv.fs_mkdtemp(vim.fs.joinpath(parent, '.nvim-copy-XXXXXX')))
      local payload = vim.fs.joinpath(stage, 'copy')
      local ok, err = pcall(function()
        local result = vim.system({ 'cp', '-RpP', source, payload }, { text = true }):wait()
        if result.code ~= 0 then error(vim.trim(result.stderr)) end
        if uv.fs_lstat(destination) then error('Already exists: ' .. destination) end
        assert(uv.fs_rename(payload, destination))
      end)
      vim.fs.rm(stage, { recursive = true })
      if not ok then error(err) end
    else
      local buffers = affected_buffers(source)
      for _, suffix in pairs(buffers) do
        if vim.fn.bufnr(destination .. suffix) ~= -1 then error('Buffer already exists: ' .. destination .. suffix) end
      end
      assert(uv.fs_rename(source, destination))
      for buf, suffix in pairs(buffers) do api.nvim_buf_set_name(buf, destination .. suffix) end
    end
  end, refresh)
end

function M.prompt_transfer(action, path, refresh)
  local parent = vim.fs.dirname(path)
  prompt_path(parent, action == 'copy' and 'Copy to: ' or 'Move to: ', vim.fs.basename(path), function(target)
    if target ~= path then M.transfer(action, path, target, refresh) end
  end)
end

return M
