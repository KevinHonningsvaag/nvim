vim.api.nvim_create_autocmd('ColorScheme', {
  callback = function()
    vim.api.nvim_set_hl(0, '@string.special.prefix.python', { fg = '#89b4fa', bold = true })
  end,
})
vim.cmd.colorscheme('catppuccin-mocha')
require('python_treesitter').setup()
