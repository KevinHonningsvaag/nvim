-- Neo-tree
require('neo-tree').setup({
  sources = { 'filesystem' },
  window = {
    position = 'left',
    mappings = {
      -- g på en mappe: bytt arbeidsdirectory (cd) til den mappen,
      -- og sett neo-tree roten til samme sted
      ['g'] = function(state)
        local node = state.tree:get_node()
        if not node then return end
        local path = node.type == 'directory' and node.path or vim.fn.fnamemodify(node.path, ':h')
        vim.cmd('cd ' .. vim.fn.fnameescape(path))
        require('neo-tree.sources.filesystem.commands').set_root(state)
      end,
    },
  },
})
local panel = require('ui.left_panel')
vim.keymap.set('n', '<leader>e', function() panel.files() end, { desc = 'Focus files' })
vim.keymap.set('n', '<leader>gg', function() panel.git(true) end, { desc = 'Focus LazyGit panel' })
vim.keymap.set('n', '<leader>l', panel.toggle, { desc = 'Toggle left panel' })
vim.keymap.set('n', '<leader>h', function() panel.files(vim.fn.expand('~')) end, { desc = 'Files in home directory' })
