-- Git: åpne status, eller se endringer i gjeldende fil
require('gitsigns').setup({})
vim.keymap.set('n', '<leader>gs', '<cmd>Git<cr>', { desc = 'Git-status' })
vim.keymap.set('n', '<leader>gd', '<cmd>Gitsigns diffthis<cr>', { desc = 'Git-diff for file' })
vim.keymap.set('n', '<leader>gp', '<cmd>Gitsigns preview_hunk<cr>', { desc = 'Show Git-change' })
vim.keymap.set('n', '<leader>gb', '<cmd>Gitsigns blame_line<cr>', { desc = 'Git blame for line' })

-- gh.nvim krever GitHub CLI (gh) og at du er logget inn med gh auth login
require('litee.lib').setup()
require('litee.gh').setup()
vim.keymap.set('n', '<leader>gh', function() require('ui.left_panel').github(true) end, { desc = 'Open GitHub panel' })
