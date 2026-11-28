-- Git: åpne status, eller se endringer i gjeldende fil
require('gitsigns').setup({})
vim.keymap.set('n', '<leader>gs', '<cmd>Git<cr>', { desc = 'Git-status' })
vim.keymap.set('n', '<leader>gd', '<cmd>Gitsigns diffthis<cr>', { desc = 'Git-diff for file' })
vim.keymap.set('n', '<leader>gp', '<cmd>Gitsigns preview_hunk<cr>', { desc = 'Show Git-change' })
vim.keymap.set('n', '<leader>gb', '<cmd>Gitsigns blame_line<cr>', { desc = 'Git blame for line' })

-- gh.nvim krever GitHub CLI (gh) og at du er logget inn med gh auth login
require('litee.lib').setup()
require('litee.gh').setup()
vim.keymap.set('n', '<leader>gho', '<cmd>GHOpenPR<cr>', { desc = 'Open pr' })
vim.keymap.set('n', '<leader>ghd', '<cmd>GHPRDetails<cr>', { desc = 'Pull request-details' })
vim.keymap.set('n', '<leader>ghp', '<cmd>LTPanel<cr>', { desc = 'Show/hide GitHub-panel' })
vim.keymap.set('n', '<leader>ghi', '<cmd>GHPreviewIssue<cr>', { desc = 'Show issue' })
