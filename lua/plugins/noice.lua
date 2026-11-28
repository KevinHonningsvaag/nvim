-- Noice: ':' vises som popup midt på skjermen, med forslag (popupmenu) under
require('noice').setup({
  presets = {
    command_palette = true, -- cmdline og forslag henger sammen
  },
  views = {
    cmdline_popup = {
      position = { row = '50%', col = '50%' },
      size = { width = 60 },
    },
    cmdline_popupmenu = {
      position = { row = '55%', col = '50%' },
      size = { width = 60, max_height = 15 },
    },
  },
})
