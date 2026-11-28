-- Lualine: mode (farge per modus), filsti+filnavn, klokke
require('lualine').setup({
  options = {
    theme = 'catppuccin',
    icons_enabled = true,
    component_separators = '',
    section_separators = '',
    refresh = { statusline = 1000 }, -- oppdater klokka hvert sekund
  },
  sections = {
    lualine_a = { 'mode' }, -- NORMAL/INSERT/... med egen farge
    lualine_b = { 'branch' },
    lualine_c = { { 'filename', path = 1 } }, -- filsti + filnavn
    lualine_x = {
      'filetype',
      { function() return os.date('%H:%M') end, icon = '󰥔 ' }, -- klokke
    },
    lualine_y = { 'progress' },
    lualine_z = { 'location' },
  },
})
