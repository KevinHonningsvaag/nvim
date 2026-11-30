local close_buffer = require('snacks.bufdelete').delete
require('bufferline').setup({
  options = {
    always_show_bufferline = false,
    close_command = close_buffer,
    right_mouse_command = close_buffer,
    offsets = { { filetype = 'file-explorer', text = 'Files', text_align = 'left' } },
  },
})
vim.keymap.set('n', 'H', '<cmd>BufferLineCyclePrev<cr>', { desc = 'left buffer' })
vim.keymap.set('n', 'L', '<cmd>BufferLineCycleNext<cr>', { desc = 'right buffer' })
vim.keymap.set('n', '[b', '<cmd>BufferLineCyclePrev<cr>', { desc = 'Last buffer' })
vim.keymap.set('n', ']b', '<cmd>BufferLineCycleNext<cr>', { desc = 'Next buffer' })
vim.keymap.set('n', '<leader>bb', '<cmd>buffer #<cr>', { desc = 'Last used buffer' })
vim.keymap.set('n', '<leader>bj', '<cmd>BufferLinePick<cr>', { desc = 'Chose buffer by letter' })
vim.keymap.set('n', '<leader>bd', close_buffer, { desc = 'Close buffer' })
