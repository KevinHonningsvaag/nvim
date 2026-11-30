-- Autopairs: skriver du ( får du () med cursor i midten
require('nvim-autopairs').setup({
  -- Standardlisten, pluss søkefeltet i ui/search.lua
  disable_filetype = { 'TelescopePrompt', 'spectre_panel', 'snacks_picker_input', 'kevinsearch-prompt' },
})
-- autopairs mapper også <CR> (for nvim-cmp, som vi ikke bruker) — fjern den
-- slik at blink.cmp sin Enter = "select_and_accept" alltid gjelder
vim.keymap.del('i', '<CR>')

-- blink.cmp: completion, Tab/Enter = aksepter forslag (som i LazyVim)
require('blink.cmp').setup({
  appearance = { nerd_font_variant = 'mono' },
  sources = {
    default = { 'lsp', 'buffer', 'path' },
  },
  keymap = {
    preset = 'super-tab',
    -- Enter aksepterer valgt forslag når menyen er oppe, ellers vanlig linjeskift
    ['<CR>'] = { 'select_and_accept', 'fallback' },
  },
})
