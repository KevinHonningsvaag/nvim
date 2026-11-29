local M = {}
local api = vim.api
local highlights = api.nvim_create_namespace('KevinVimGitHub')

-- Each buffer line corresponds to one gh item. Actions can use the selected
-- item's kind and number without parsing its display text.
function M.selected(win)
  win = win or 0
  local buf = api.nvim_win_get_buf(win)
  local items = vim.b[buf].github_items
  local item = items and items[api.nvim_win_get_cursor(win)[1]]
  if item then return item, vim.b[buf].github_kind, vim.b[buf].github_root end
end

function M.open(root, focus)
  local buf = api.nvim_create_buf(false, true)
  local tab = api.nvim_get_current_tabpage()
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'github-panel'
  vim.b[buf].github_root = root
  local win = api.nvim_open_win(buf, focus, { split = 'left', win = -1, width = 40 })
  local wo = vim.wo[win]
  wo.winfixwidth = true
  wo.number = false
  wo.relativenumber = false
  wo.signcolumn = 'no'
  wo.cursorline = true
  wo.wrap = true
  wo.linebreak = true
  wo.breakindent = true

  local request
  local function render(lines)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    api.nvim_buf_clear_namespace(buf, highlights, 0, -1)
    vim.bo[buf].modifiable = false
  end

  local closing = {}
  local function load(kind, selected_number)
    local previous = vim.b[buf].github_kind
    if selected_number then
      vim.t[tab]['github_selected_' .. kind] = selected_number
    elseif previous then
      local item = M.selected(win)
      if item then vim.t[tab]['github_selected_' .. previous] = item.number end
    end
    if request then request:kill(15) end
    vim.t[tab].github_kind = kind
    vim.b[buf].github_kind = kind
    vim.b[buf].github_items = {}
    local issues = kind == 'issue'
    wo.winbar = (issues and '%#Title#' or '%#Comment#') .. ' 1 Issues  '
      .. (issues and '%#Comment#' or '%#Title#') .. ' 2 Pull requests%*'
    if issues then
      vim.keymap.set('n', 'c', function()
        local item = M.selected(win)
        if not item or closing[item.number] then return end
        closing[item.number] = true
        local function finish(result)
          closing[item.number] = nil
          if result.code ~= 0 then
            vim.notify('Could not close #' .. item.number .. ': ' .. vim.trim(result.stderr or ''), vim.log.levels.ERROR)
            return
          end
          vim.notify('Closed issue #' .. item.number)
          if api.nvim_buf_is_valid(buf) and vim.b[buf].github_kind == 'issue' then load('issue') end
        end
        local ok, err = pcall(vim.system, { 'gh', 'issue', 'close', tostring(item.number) }, {
          cwd = root, text = true, env = { GH_PROMPT_DISABLED = '1' },
        }, vim.schedule_wrap(finish))
        if not ok then finish({ code = -1, stderr = tostring(err) }) end
      end, { buffer = buf, desc = 'Close selected issue' })
    elseif previous == 'issue' then
      vim.keymap.del('n', 'c', { buffer = buf })
    end
    render({ 'Loading…' })
    local job
    job = vim.system({ 'gh', kind, 'list', '--json', 'number,title' }, {
      cwd = root, text = true, env = { GH_PROMPT_DISABLED = '1' },
    }, vim.schedule_wrap(function(result)
      if request ~= job or not api.nvim_buf_is_valid(buf) then return end
      request = nil
      if result.code ~= 0 then
        local message = vim.trim(result.stderr or '')
        render(vim.split(message ~= '' and message or 'GitHub request failed', '\n', { plain = true }))
        return
      end
      local ok, items = pcall(vim.json.decode, result.stdout)
      if not ok or not vim.islist(items) then
        render({ 'Could not read the GitHub list.' })
        return
      end
      vim.b[buf].github_items = items
      if #items == 0 then
        render({ issues and 'No open issues' or 'No open pull requests' })
        return
      end
      local lines, row = {}, 1
      for i, item in ipairs(items) do
        lines[i] = ('#%d  %s'):format(item.number, item.title:gsub('%s+', ' '))
        if item.number == vim.t[tab]['github_selected_' .. kind] then row = i end
      end
      render(lines)
      for i, item in ipairs(items) do
        api.nvim_buf_set_extmark(buf, highlights, i - 1, 0, {
          end_col = 1 + #tostring(item.number), hl_group = 'Number',
        })
      end
      api.nvim_win_set_cursor(win, { row, 0 })
    end))
    request = job
  end

  api.nvim_create_autocmd('BufWipeout', { buffer = buf, once = true, callback = function()
    if request then request:kill(15); request = nil end
  end })
  for key, kind in pairs({ ['1'] = 'issue', ['2'] = 'pr' }) do
    vim.keymap.set('n', key, function() load(kind) end, { buffer = buf, desc = 'Show ' .. kind .. ' list' })
  end
  local forms = {}
  vim.keymap.set('n', 'a', function()
    local kind = vim.b[buf].github_kind
    if forms[kind] and api.nvim_win_is_valid(forms[kind]) then
      api.nvim_set_current_win(forms[kind])
      return
    end
    forms[kind] = require('github.create_form').open(root, kind, function(number)
      if api.nvim_buf_is_valid(buf) and vim.b[buf].github_kind == kind then load(kind, number) end
    end)
  end, { buffer = buf, desc = 'Create issue or pull request' })
  vim.keymap.set('n', 'r', function() load(vim.b[buf].github_kind) end, { buffer = buf, desc = 'Refresh list' })
  vim.keymap.set('n', 'q', function() api.nvim_win_close(win, true) end, { buffer = buf, desc = 'Close GitHub panel' })
  load(vim.t[tab].github_kind or 'issue')
  return buf
end

return M
