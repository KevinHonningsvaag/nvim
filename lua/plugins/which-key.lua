-- Which-key: viser popup med tilgjengelige kommandoer etter space
require('which-key').setup({
  win = {
    col = math.huge, -- popup på høyre side (ikke bunnen)
    row = 0, -- øverst til høyre
    border = 'rounded',
  },
  spec = {
    { '<leader>t', group = 'Terminal' },
    { '<leader>tu', group = 'uv' },
    { '<leader>b', group = 'Buffers' },
    { '<leader>r', group = 'REPL (iron.nvim)' },
    { '<leader>g', group = 'Git' },
    { '<leader>s', group = 'Search' },
    { '<leader>h', desc = 'Fileexplorer at (~)' },
    { '<leader>w', desc = 'Save file' },
    { '<leader>q', desc = 'Close window' },
  },
})
