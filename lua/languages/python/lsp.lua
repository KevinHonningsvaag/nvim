-- Velger hvilken Python-typesjekker (LSP) som kjører: ty eller basedpyright.
-- Bare én av dem er aktiv om gangen; ruff kjører uansett (formatering og lint).
--
--   :PythonLsp                 viser hvilken som er aktiv
--   :PythonLsp ty|basedpyright bytter i alle åpne Python-filer og husker valget
--
-- Valget lagres i stdpath('state') (~/.local/state/nvim) og brukes ved neste oppstart.
-- Konfigurasjonen for hver av dem ligger i lsp/ty.lua og lsp/basedpyright.lua.
local M = {}

M.checkers = { 'ty', 'basedpyright' }
local DEFAULT = 'ty'
local state_file = vim.fs.joinpath(vim.fn.stdpath('state'), 'kevinvim-python-lsp')

local function valid(name)
  return vim.list_contains(M.checkers, name)
end

-- Programmet hver typesjekker kjører (se også :Tools).
local binaries = { ty = 'ty', basedpyright = 'basedpyright-langserver' }

local function installed(name)
  if vim.fn.executable(binaries[name]) == 1 then return true end
  vim.notify(('Python LSP %s is not installed: uv tool install %s'):format(name, name), vim.log.levels.WARN)
  return false
end

local function saved()
  local file = io.open(state_file, 'r')
  if not file then return DEFAULT end
  local name = vim.trim(file:read('*a') or '')
  file:close()
  return valid(name) and name or DEFAULT
end

local function save(name)
  vim.fn.mkdir(vim.fs.dirname(state_file), 'p')
  local file = io.open(state_file, 'w')
  if not file then
    vim.notify('Could not save Python LSP choice to ' .. state_file, vim.log.levels.WARN)
    return
  end
  file:write(name .. '\n')
  file:close()
end

local current

function M.current()
  return current
end

function M.use(name)
  if not valid(name) then
    vim.notify(('Unknown Python LSP %q (choose %s)'):format(name, table.concat(M.checkers, ' or ')), vim.log.levels.ERROR)
    return
  end
  if not installed(name) then return end
  save(name)
  if name == current then
    vim.notify('Python LSP is already ' .. name)
    return
  end
  -- Disabling stops the running clients; enabling attaches to open Python buffers.
  -- Stop only once the old client has started and answered what it was asked:
  -- ty answers requests still in flight at shutdown with an error, which Neovim
  -- shows as "ty: -32600: Shutdown already requested".
  if current then
    vim.wait(3000, function()
      return vim.iter(vim.lsp.get_clients({ name = current })):all(function(client)
        return client.initialized and vim.tbl_isempty(client.requests)
      end)
    end, 20)
    vim.lsp.enable(current, false)
  end
  current = name
  -- After a quick switch back and forth, the old client of `name` may still be
  -- shutting down, and new buffers would attach to it. Wait until it is gone.
  vim.wait(3000, function() return #vim.lsp.get_clients({ name = name }) == 0 end, 20)
  vim.lsp.enable(name)
  -- enable() starts the client on the next loop iteration. Wait for it, so a quick
  -- switch back finds it and stops it instead of leaving both running.
  local python_open = vim.iter(vim.api.nvim_list_bufs()):any(function(buf)
    return vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == 'python' and vim.bo[buf].buftype == ''
  end)
  if python_open then
    vim.wait(3000, function() return #vim.lsp.get_clients({ name = name }) > 0 end, 20)
  end
  vim.notify('Python LSP: ' .. name)
end

-- Neovim asks for (pulls) diagnostics only for the buffer you edit. basedpyright
-- then asks Neovim to re-pull every open file (workspace/diagnostic/refresh), so
-- an error in another file caused by your edit updates too. ty doesn't (as of
-- 0.0.115), so such errors stayed on screen until that file was saved. Do the
-- refresh on ty's behalf, shortly after you stop typing.
local function refresh_ty_after_changes()
  local timer = assert(vim.uv.new_timer())
  vim.api.nvim_create_autocmd('LspNotify', {
    group = vim.api.nvim_create_augroup('KevinVimTyRefresh', { clear = true }),
    callback = function(args)
      if args.data.method ~= 'textDocument/didChange' then return end
      local client = vim.lsp.get_client_by_id(args.data.client_id)
      if not client or client.name ~= 'ty' then return end
      local id = client.id
      timer:stop()
      timer:start(300, 0, vim.schedule_wrap(function()
        if vim.lsp.get_client_by_id(id) then
          vim.lsp.handlers['workspace/diagnostic/refresh'](nil, nil, { client_id = id, method = 'workspace/diagnostic/refresh' })
        end
      end))
    end,
  })
end

function M.setup()
  current = saved()
  if vim.fn.executable(binaries[current]) == 1 then vim.lsp.enable(current) end
  refresh_ty_after_changes()
  vim.api.nvim_create_user_command('PythonLsp', function(opts)
    if opts.args == '' then
      vim.notify('Python LSP: ' .. current)
    else
      M.use(opts.args)
    end
  end, {
    nargs = '?',
    complete = function() return M.checkers end,
    desc = 'Show or switch the Python type checker (ty or basedpyright)',
  })
end

return M
