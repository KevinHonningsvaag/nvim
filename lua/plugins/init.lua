-- Plugins: Neovim 0.12 har innebygd vim.pack, så du trenger ingen pluginmanager.
-- Legg til flere plugins her etter hvert.
vim.pack.add({
  -- Git: status/kommandoer og endringer i margen
  'https://github.com/tpope/vim-fugitive',
  'https://github.com/lewis6991/gitsigns.nvim',
  -- GitHub: pull requests og kodegjennomgang
  'https://github.com/ldelossa/litee.nvim',
  'https://github.com/ldelossa/gh.nvim',
  -- Iron: kjør kode i REPL fra editoren
  'https://github.com/Vigemus/iron.nvim',
  -- Jupyter-notebooks (.ipynb)
  { src = 'https://github.com/sheng-tse/jupynvim', version = vim.version.range('*') },
})

require('plugins.git')
require('plugins.jupynvim')
