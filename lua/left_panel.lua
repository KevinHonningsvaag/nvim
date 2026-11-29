local M = {}
local tree = require('neo-tree.command')

local function panel_window(view)
  local buf = vim.t['left_panel_' .. view]
  return buf and vim.fn.bufwinid(buf) or -1
end

local function hide(view)
  local win = panel_window(view)
  if win ~= -1 then vim.api.nvim_win_hide(win) end
end

function M.files(dir)
  hide('git')
  hide('github')
  vim.t.left_panel_view = 'files'
  tree.execute({ action = 'focus', source = 'filesystem', position = 'left', dir = dir })
end

function M.git(focus)
  local win = panel_window('git')
  if win ~= -1 then
    if focus then
      vim.api.nvim_set_current_win(win)
      vim.cmd.startinsert()
    end
    return
  end

  local root = vim.fs.root(vim.fn.getcwd(), '.git') or vim.fs.root(0, '.git')
  if not root or vim.fn.executable('lazygit') == 0 then
    vim.notify(root and 'LazyGit is not installed' or 'Open a Git repository first', vim.log.levels.WARN)
    return
  end

  hide('github')
  tree.execute({ action = 'close', source = 'filesystem', position = 'left' })
  local tab = vim.api.nvim_get_current_tabpage()
  local buf = vim.t.left_panel_git
  if buf and vim.api.nvim_buf_is_valid(buf) and vim.b[buf].git_root ~= root then
    vim.api.nvim_buf_delete(buf, { force = true })
    buf = nil
  end
  local fresh = not (buf and vim.api.nvim_buf_is_valid(buf))
  if fresh then buf = vim.api.nvim_create_buf(false, true) end
  win = vim.api.nvim_open_win(buf, focus, { split = 'left', win = -1, width = 40 })
  vim.wo[win].winfixwidth = true
  if fresh then
    vim.t.left_panel_git = buf
    vim.b[buf].git_root = root
    vim.bo[buf].bufhidden = 'hide'
    vim.api.nvim_buf_call(buf, function()
      vim.fn.jobstart({ 'lazygit', '--screen-mode', 'full', 'status' }, {
        term = true, cwd = root,
        on_exit = vim.schedule_wrap(function()
          if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
        end),
      })
    end)
    vim.api.nvim_create_autocmd('TabClosed', {
      group = vim.api.nvim_create_augroup('LeftPanelGit' .. buf, {}),
      callback = function()
        vim.schedule(function()
          if not vim.api.nvim_tabpage_is_valid(tab) and vim.api.nvim_buf_is_valid(buf) then
            vim.api.nvim_buf_delete(buf, { force = true })
          end
        end)
      end,
    })
    vim.api.nvim_create_autocmd('BufWipeout', { buffer = buf, once = true, callback = function()
      vim.api.nvim_del_augroup_by_name('LeftPanelGit' .. buf)
    end })
  end
  vim.t.left_panel_view = 'git'
  if focus then vim.cmd.startinsert() end
end

function M.github(focus)
  local win = panel_window('github')
  local root = vim.fs.root(vim.fn.getcwd(), '.git') or vim.fs.root(0, '.git')
  if not root or vim.fn.executable('gh') == 0 then
    vim.notify(root and 'GitHub CLI is not installed' or 'Open a Git repository first', vim.log.levels.WARN)
    return
  end
  if win ~= -1 and vim.b[vim.t.left_panel_github].github_root == root then
    if focus then vim.api.nvim_set_current_win(win) end
    return
  end
  hide('github')
  hide('git')
  tree.execute({ action = 'close', source = 'filesystem', position = 'left' })
  vim.t.left_panel_github = require('github_panel').open(root, focus)
  vim.t.left_panel_view = 'github'
end

function M.toggle()
  local view = vim.t.left_panel_view
  if view == 'git' or view == 'github' then
    if panel_window(view) == -1 then M[view](false) else hide(view) end
  else
    tree.execute({ action = 'show', toggle = true, source = 'filesystem', position = 'left' })
  end
end

return M
