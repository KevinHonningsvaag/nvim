-- Tastatursnarveier
vim.keymap.set('n', '<leader>w', '<cmd>write<cr>', { desc = 'Save file' })
vim.keymap.set('n', '<leader>q', '<cmd>quit<cr>', { desc = 'Close window' })

local terminal = require('ui.bottom_terminal')
vim.keymap.set('n', '<leader>tt', terminal.open, { desc = 'Open shell' })
vim.keymap.set('n', '<leader>tr', terminal.run_file, { desc = 'Run current file' })
vim.keymap.set('n', '<leader>tut', function() terminal.run_uv('pytest') end, { desc = 'uv run pytest' })
vim.keymap.set('n', '<leader>tub', function() terminal.run_uv('basedpyright') end, { desc = 'uv run basedpyright' })

local panel = require('ui.left_panel')
vim.keymap.set('n', '<leader>e', function() panel.files() end, { desc = 'Focus files' })
vim.keymap.set('n', '<leader>gg', function() panel.git(true) end, { desc = 'Focus LazyGit panel' })
vim.keymap.set('n', '<leader>l', panel.toggle, { desc = 'Toggle left panel' })
vim.keymap.set('n', '<leader>h', function() panel.files(vim.fn.expand('~')) end, { desc = 'Files in home directory' })

-- Søk: <Tab> i søkevinduet bytter mellom modusene
vim.keymap.set('n', '<leader>sf', function() require('ui.search').open('files') end, { desc = 'Search files' })
vim.keymap.set('n', '<leader>sd', function() require('ui.search').open('dirs') end, { desc = 'Search directories' })
vim.keymap.set('n', '<leader>sc', function() require('ui.search').open('content') end, { desc = 'Search file contents' })
vim.keymap.set('n', '<leader>si', function() require('ui.search').open_in_file() end, { desc = 'Search in current file' })
