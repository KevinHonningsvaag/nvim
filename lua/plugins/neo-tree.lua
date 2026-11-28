-- Neo-tree
require('neo-tree').setup({
  window = {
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
vim.keymap.set('n', '<leader>e', '<cmd>Neotree toggle<cr>', { desc = 'File explorer' })
-- space h: filutforsker i hjemmemappen (~ = /Users/kevinhonningsvag)
vim.keymap.set('n', '<leader>h', function()
  require('neo-tree.command').execute({ toggle = true, dir = vim.fn.expand('~') })
end, { desc = 'Fileexplorer at (~)' })
