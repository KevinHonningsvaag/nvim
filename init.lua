
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

-- Grunnleggende innstillinger
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.smartindent = true
vim.opt.termguicolors = true
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.updatetime = 250
vim.opt.timeoutlen = 1000
vim.opt.scrolloff = 8
vim.opt.signcolumn = 'yes'
vim.opt.fillchars:append({ eob = ' ' }) -- skjul ~ etter slutten av filen
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.wildmenu = true
vim.opt.wildmode = 'longest:full,full'

-- Tastatursnarveier
vim.keymap.set('n', '<leader>w', '<cmd>write<cr>', { desc = 'Save file' })
vim.keymap.set('n', '<leader>q', '<cmd>quit<cr>', { desc = 'Close window' })

local terminal = require('bottom_terminal')
vim.keymap.set('n', '<leader>tt', terminal.open, { desc = 'Open shell' })
vim.keymap.set('n', '<leader>tr', terminal.run_file, { desc = 'Run current file' })
vim.keymap.set('n', '<leader>tut', function() terminal.run_uv('pytest') end, { desc = 'uv run pytest' })
vim.keymap.set('n', '<leader>tub', function() terminal.run_uv('basedpyright') end, { desc = 'uv run basedpyright' })

require('plugins')
