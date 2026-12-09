-- Bridge to the long-running Rust helper: the kevinvim-sidecar crate in the Cargo
-- workspace in rust/ (protocol in rust/crates/kevinvim-sidecar/src/main.rs, logic
-- in rust/crates/kevinvim-core).
--
--   local id = require('rust').request(command, args, callback, on_part)
--       async; callback(err, payload) on the main loop. on_part(payload) (optional)
--       receives results a streaming command sends before its final response.
--   require('rust').cancel(id)                                    -- ask a running request to stop
--   require('rust').request_sync(command, args)                   -- returns payload or nil, err
--
-- The server is built with Cargo on first use (cached by a hash of the Rust
-- sources) and started once; later requests reuse the same process. If it dies,
-- the next request starts a new one. :RustRestart rebuilds after editing the Rust code.
local M = {}
local uv = vim.uv
local root = vim.fs.joinpath(vim.fn.stdpath('config'), 'rust')
local cache = vim.fs.joinpath(vim.fn.stdpath('cache'), 'kevinvim-rust')
local binary, server
local next_id = 0

local function read(path)
  local file = assert(io.open(path, 'rb'))
  local content = file:read('*a')
  file:close()
  return content
end

-- Every file that affects the build: manifests, the lockfile and Rust sources in
-- all crates. Build output (target/) and hidden directories are skipped.
local function sources()
  local files = {}
  local function skip(dir)
    local name = vim.fs.basename(dir)
    return name ~= 'target' and name:sub(1, 1) ~= '.'
  end
  for name, kind in vim.fs.dir(root, { depth = math.huge, skip = skip }) do
    local base = vim.fs.basename(name)
    if kind == 'file' and (name:match('%.rs$') or base == 'Cargo.toml' or base == 'Cargo.lock') then
      files[#files + 1] = name
    end
  end
  table.sort(files)
  return files
end

local function build()
  if binary then return binary end
  local parts = {}
  for _, name in ipairs(sources()) do
    local ok, content = pcall(read, vim.fs.joinpath(root, name))
    parts[#parts + 1] = name .. '\0' .. (ok and content or '')
  end
  local hash = vim.fn.sha256(table.concat(parts, '\0'))
  local path = vim.fs.joinpath(cache, hash)
  if vim.fn.executable(path) == 0 then
    if vim.fn.executable('cargo') == 0 then error('Rust helper needs cargo (https://rustup.rs)', 0) end
    vim.notify('Building Rust helper…')
    vim.cmd.redraw()
    vim.fn.mkdir(cache, 'p')
    local target = vim.fs.joinpath(cache, 'target')
    local result = vim.system({
      'cargo', 'build', '--release', '--quiet', '--package', 'kevinvim-sidecar',
      '--manifest-path', vim.fs.joinpath(root, 'Cargo.toml'), '--target-dir', target,
    }, { text = true }):wait()
    if result.code ~= 0 then error('Building Rust helper failed:\n' .. result.stderr, 0) end
    local tmp = path .. '.' .. vim.fn.getpid()
    assert(uv.fs_copyfile(vim.fs.joinpath(target, 'release', 'kevinvim-sidecar'), tmp))
    assert(uv.fs_rename(tmp, path))
    -- Remove binaries from older source versions. Running processes keep working.
    for name in vim.fs.dir(cache) do
      if name ~= hash and name:match('^%x+$') then os.remove(vim.fs.joinpath(cache, name)) end
    end
  end
  binary = path
  return path
end

local function start()
  if server then return server end
  local state = { pending = {}, parts = {}, stderr = {} }
  local buffer = ''
  -- Runs in a libuv callback: only plain Lua here, callers schedule their own work.
  local function on_stdout(err, data)
    if err or not data then return end
    buffer = buffer .. data
    while true do
      local header_end = buffer:find('\n', 1, true)
      if not header_end then return end
      local id, status, len = buffer:sub(1, header_end - 1):match('^(%d+) (%a+) (%d+)$')
      if not id then
        state.handle:kill('sigterm')
        return
      end
      len = tonumber(len)
      if #buffer < header_end + len then return end
      local payload = buffer:sub(header_end + 1, header_end + len)
      buffer = buffer:sub(header_end + len + 1)
      id = tonumber(id)
      if status == 'part' then
        local on_part = state.parts[id]
        if on_part then on_part(payload) end
      else
        local callback = state.pending[id]
        state.pending[id], state.parts[id] = nil, nil
        if callback then
          if status == 'ok' then callback(nil, payload) else callback(payload) end
        end
      end
    end
  end
  local ok, handle = pcall(vim.system, { build() }, {
    stdin = true,
    stdout = on_stdout,
    stderr = function(_, data) if data then table.insert(state.stderr, data) end end,
  }, function(result)
    if server == state then server = nil end
    local message = ('Rust helper exited (code %d)'):format(result.code)
    local stderr = vim.trim(table.concat(state.stderr))
    if stderr ~= '' then message = message .. ': ' .. stderr end
    for _, callback in pairs(state.pending) do callback(message) end
    state.pending, state.parts = {}, {}
  end)
  if not ok then
    binary = nil -- e.g. the cached binary was removed; rebuild on the next request
    error(handle, 0)
  end
  state.handle = handle
  server = state
  return state
end

-- `callback` and `on_part` are called from a libuv callback (fast context).
local function send(command, args, callback, on_part)
  local ok, state = pcall(start)
  if not ok then return callback(tostring(state)) end
  next_id = next_id + 1
  local body = table.concat(args or {}, '\0')
  state.pending[next_id] = callback
  state.parts[next_id] = on_part
  state.handle:write(('%d %s %d\n'):format(next_id, command, #body) .. body)
  return next_id
end

-- vim.schedule runs callbacks in order, so every part arrives before the final callback.
function M.request(command, args, callback, on_part)
  return send(command, args, vim.schedule_wrap(callback), on_part and vim.schedule_wrap(on_part))
end

function M.cancel(id)
  if id and server and server.pending[id] then send('cancel', { tostring(id) }, function() end) end
end

function M.request_sync(command, args, timeout)
  local done, err, payload = false, nil, nil
  send(command, args, function(e, p) done, err, payload = true, e, p end)
  if not vim.wait(timeout or 5000, function() return done end, 1) then
    return nil, 'Rust helper timed out on ' .. command
  end
  if err then return nil, err end
  return payload
end

function M.restart()
  if server then
    local old = server
    server = nil
    old.handle:kill('sigterm')
  end
  binary = nil
end

vim.api.nvim_create_user_command('RustRestart', function()
  M.restart()
  local payload, err = M.request_sync('ping', {}, 60000)
  vim.notify(payload and 'Rust helper restarted' or err, payload and vim.log.levels.INFO or vim.log.levels.ERROR)
end, { desc = 'Rebuild and restart the Rust helper' })

return M
