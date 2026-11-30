-- Startskjerm vises bare når KevinVim åpnes uten fil eller mappe.
local logo = vim.fn.readfile(vim.fs.joinpath(vim.fn.stdpath('config'), 'assets/logo_2.txt'))
local logo_width = vim.fn.max(vim.tbl_map(vim.fn.strdisplaywidth, logo))
-- Snacks sentrerer hver linje. Lik bredde bevarer formen på ringen.
local header = vim.tbl_map(function(line)
  return line .. string.rep(' ', logo_width - vim.fn.strdisplaywidth(line))
end, logo)
require('ui.dashboard').setup(logo)

-- Snacks dashboard: startside med Yggdrasil-logo når du åpner uten fil
require('snacks').setup({
  dashboard = {
    enabled = true,
    width = logo_width,
    -- Standardseksjonen «startup» krever lazy.nvim. KevinVim bruker vim.pack.
    sections = {
      { section = 'header' },
      { section = 'keys', gap = 1, padding = 1 },
    },
    preset = {
      header = table.concat(header, '\n'),
      keys = {
        { icon = ' ', key = 'e', desc = 'Filutforsker', action = function() require('ui.left_panel').files() end },
        { icon = ' ', key = 'h', desc = 'Hjemmemappe (~)', action = function() require('ui.left_panel').files(vim.fn.expand('~')) end },
        { icon = '\u{f002} ', key = 's', desc = 'Søk', action = function() require('ui.search').open('files') end },
        { icon = ' ', key = 'n', desc = 'Ny fil', action = ':enew' },
        { icon = ' ', key = 'q', desc = 'Avslutt', action = ':qa' },
      },
    },
  },
})

-- Logo-farge: catppuccin-blå, samme som LazyVim bruker nå
vim.api.nvim_set_hl(0, 'SnacksDashboardHeader', { fg = '#89b4fa' })
