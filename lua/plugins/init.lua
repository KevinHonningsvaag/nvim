-- Plugins: Neovim 0.12 har innebygd vim.pack, så du trenger ingen pluginmanager.
-- Legg til flere plugins her etter hvert.
vim.pack.add({
  'https://github.com/catppuccin/nvim',
  -- Neo-tree (filutforsker) med avhengigheter
  'https://github.com/nvim-neo-tree/neo-tree.nvim',
  'https://github.com/nvim-lua/plenary.nvim',
  'https://github.com/MunifTanjim/nui.nvim',
  'https://github.com/nvim-tree/nvim-web-devicons',
  -- Noice: ':' som popup midt på skjermen, med forslag
  'https://github.com/folke/noice.nvim',
  -- Lualine: statuslinje nede
  'https://github.com/nvim-lualine/lualine.nvim',
  -- Bufferline: åpne filer øverst, som i LazyVim
  'https://github.com/akinsho/bufferline.nvim',
  -- Git: status/kommandoer og endringer i margen
  'https://github.com/tpope/vim-fugitive',
  'https://github.com/lewis6991/gitsigns.nvim',
  -- GitHub: pull requests og kodegjennomgang
  'https://github.com/ldelossa/litee.nvim',
  'https://github.com/ldelossa/gh.nvim',
  -- Mason: installerer LSP-servere, formattere, lintere osv. (:Mason)
  'https://github.com/mason-org/mason.nvim',
  -- LSP: konfigurasjon av språkservere + bro mellom Mason og lspconfig
  'https://github.com/neovim/nvim-lspconfig',
  'https://github.com/williamboman/mason-lspconfig',
  -- blink.cmp: completion (Tab fullfører) + tilhørende native lib
  'https://github.com/saghen/blink.lib',
  'https://github.com/saghen/blink.cmp',
  -- Autopairs: ( blir til () med cursor i midten
  'https://github.com/windwp/nvim-autopairs',
  -- Iron: kjør kode i REPL fra editoren
  'https://github.com/Vigemus/iron.nvim',
  { src = 'https://github.com/KevinHonningsvaag/uv.nvim', version = '2/feature/pytest' },
  -- Jupyter-notebooks (.ipynb)
  { src = 'https://github.com/sheng-tse/jupynvim', version = vim.version.range('*') },
  -- Which-key: popup med forslag når du trykker space (leader)
  'https://github.com/folke/which-key.nvim',
  -- Snacks: startside (dashboard) med logo
  'https://github.com/folke/snacks.nvim',
})

require('plugins.theme')
require('plugins.neo-tree')
require('plugins.git')
require('plugins.noice')
require('plugins.bufferline')
require('plugins.lualine')
require('plugins.lsp')
require('plugins.completion')
require('plugins.jupynvim')
require('plugins.iron')
require('plugins.which-key')
require('plugins.snacks')
require('plugins.uv')
