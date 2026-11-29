local M = {}
local api = vim.api

function M.open(root, kind, on_created)
  local label = kind == 'pr' and 'pull request' or 'issue'
  local heading = ' New ' .. label .. ' '
  if kind == 'pr' then
    local function git_value(args)
      local result = vim.system(vim.list_extend({ 'git' }, args), { cwd = root, text = true }):wait()
      return vim.trim(result.stdout or '')
    end
    local branch = git_value({ 'branch', '--show-current' })
    if branch == '' then
      vim.notify('Check out a branch before creating a pull request', vim.log.levels.WARN)
      return
    end
    local base = git_value({ 'config', '--get', 'branch.' .. branch .. '.gh-merge-base' })
    heading = ' New PR: ' .. branch .. ' → ' .. (base ~= '' and base or 'repo default') .. ' '
  end
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'markdown'
  local width = math.max(1, math.min(72, vim.o.columns - 4))
  local height = math.max(1, math.min(14, vim.o.lines - 5))
  local win = api.nvim_open_win(buf, true, {
    relative = 'editor', width = width, height = height,
    col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
    row = math.max(0, math.floor((vim.o.lines - height - 2) / 2)),
    border = 'rounded', style = 'minimal', title = heading,
    footer = ' Normal mode: Enter to create · q to cancel ',
  })
  vim.wo[win].winbar = ' First line: title  ·  Following lines: description'
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  local sending = false

  local function submit()
    if sending then return end
    local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
    local title = vim.trim(table.remove(lines, 1))
    if title == '' then
      vim.notify('Enter a title on the first line', vim.log.levels.WARN)
      api.nvim_win_set_cursor(win, { 1, 0 })
      vim.cmd.startinsert()
      return
    end
    sending = true
    vim.bo[buf].modifiable = false
    api.nvim_win_set_config(win, { title = ' Creating ' .. label .. '… ' })
    local function finish(result)
      sending = false
      if result.code ~= 0 then
        if api.nvim_buf_is_valid(buf) then vim.bo[buf].modifiable = true end
        if api.nvim_win_is_valid(win) then api.nvim_win_set_config(win, { title = heading }) end
        vim.notify(vim.trim(result.stderr or '') ~= '' and vim.trim(result.stderr) or ('Could not create ' .. label), vim.log.levels.ERROR)
        return
      end
      if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
      local url = vim.trim(result.stdout or '')
      vim.notify('Created ' .. label .. (url ~= '' and ': ' .. url or ''))
      on_created(tonumber(url:match('/(%d+)/?$')))
    end
    local ok, err = pcall(vim.system, { 'gh', kind, 'create', '--title', title, '--body-file', '-' }, {
      cwd = root, text = true, stdin = table.concat(lines, '\n'), env = { GH_PROMPT_DISABLED = '1' },
    }, vim.schedule_wrap(finish))
    if not ok then finish({ code = -1, stderr = tostring(err) }) end
  end

  vim.keymap.set('n', '<CR>', submit, { buffer = buf, desc = 'Create ' .. label })
  vim.keymap.set('n', 'q', function()
    if not sending then api.nvim_win_close(win, true) end
  end, { buffer = buf, desc = 'Cancel ' .. label })
  vim.cmd.startinsert()
  return win
end

return M
