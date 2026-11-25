-- Kevinvim — din egen Neovim-config, bygget fra bunnen av.
-- Med aliases.zsh lastet i zsh åpner `nvim` KevinVim og `lazyvim` LazyVim.
-- Merk: med NVIM_APPNAME får du også egne mapper for plugins/data/state
-- (~/.local/share/kevinvim), så ingenting kolliderer med LazyVim.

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
  -- Jupyter-notebooks (.ipynb)
  { src = 'https://github.com/sheng-tse/jupynvim', version = vim.version.range('*') },
  -- Which-key: popup med forslag når du trykker space (leader)
  'https://github.com/folke/which-key.nvim',
  -- Snacks: startside (dashboard) med logo
  'https://github.com/folke/snacks.nvim',
})

-- Fargetema
vim.api.nvim_create_autocmd('ColorScheme', {
  callback = function()
    vim.api.nvim_set_hl(0, '@string.special.prefix.python', { fg = '#89b4fa', bold = true })
  end,
})
vim.cmd.colorscheme('catppuccin-mocha')
require('python_treesitter').setup()

-- Startskjerm vises bare når KevinVim åpnes uten fil eller mappe.
local logo = vim.fn.readfile(vim.fs.joinpath(vim.fn.stdpath('config'), 'logo_2.txt'))
local logo_width = vim.fn.max(vim.tbl_map(vim.fn.strdisplaywidth, logo))
-- Snacks sentrerer hver linje. Lik bredde bevarer formen på ringen.
local header = vim.tbl_map(function(line)
  return line .. string.rep(' ', logo_width - vim.fn.strdisplaywidth(line))
end, logo)
require('dashboard').setup(logo)

-- Neo-tree
require('neo-tree').setup({
  window = {
    mappings = {
      -- g på en mappe: bytt arbeidsdirectory (cd) til den mappen,
      -- og sett neo-tree roten til samme sted
      ['g'] = function(state)
        local node = state.tree:get_node()
        if not node then return end
        local path = node.type == 'directory' and node.path or vim.fn.fnamemodify(node.path, ':h')
        vim.cmd('cd ' .. vim.fn.fnameescape(path))
        require('neo-tree.sources.filesystem.commands').set_root(state)
      end,
    },
  },
})
vim.keymap.set('n', '<leader>e', '<cmd>Neotree toggle<cr>', { desc = 'File explorer' })
-- space h: filutforsker i hjemmemappen (~ = /Users/kevinhonningsvag)
vim.keymap.set('n', '<leader>h', function()
  require('neo-tree.command').execute({ toggle = true, dir = vim.fn.expand('~') })
end, { desc = 'Fileexplorer at (~)' })

-- Git: åpne status, eller se endringer i gjeldende fil
require('gitsigns').setup({})
vim.keymap.set('n', '<leader>gs', '<cmd>Git<cr>', { desc = 'Git-status' })
vim.keymap.set('n', '<leader>gd', '<cmd>Gitsigns diffthis<cr>', { desc = 'Git-diff for file' })
vim.keymap.set('n', '<leader>gp', '<cmd>Gitsigns preview_hunk<cr>', { desc = 'Show Git-change' })
vim.keymap.set('n', '<leader>gb', '<cmd>Gitsigns blame_line<cr>', { desc = 'Git blame for line' })

-- gh.nvim krever GitHub CLI (gh) og at du er logget inn med gh auth login
require('litee.lib').setup()
require('litee.gh').setup()
vim.keymap.set('n', '<leader>gho', '<cmd>GHOpenPR<cr>', { desc = 'Open pr' })
vim.keymap.set('n', '<leader>ghd', '<cmd>GHPRDetails<cr>', { desc = 'Pull request-details' })
vim.keymap.set('n', '<leader>ghp', '<cmd>LTPanel<cr>', { desc = 'Show/hide GitHub-panel' })
vim.keymap.set('n', '<leader>ghi', '<cmd>GHPreviewIssue<cr>', { desc = 'Show issue' })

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

local close_buffer = require('snacks.bufdelete').delete
require('bufferline').setup({
  options = {
    always_show_bufferline = false,
    close_command = close_buffer,
    right_mouse_command = close_buffer,
    offsets = { { filetype = 'neo-tree', text = 'Neo-tree', text_align = 'left' } },
  },
})
vim.keymap.set('n', 'H', '<cmd>BufferLineCyclePrev<cr>', { desc = 'left buffer' })
vim.keymap.set('n', 'L', '<cmd>BufferLineCycleNext<cr>', { desc = 'right buffer' })
vim.keymap.set('n', '[b', '<cmd>BufferLineCyclePrev<cr>', { desc = 'Last buffer' })
vim.keymap.set('n', ']b', '<cmd>BufferLineCycleNext<cr>', { desc = 'Next buffer' })
vim.keymap.set('n', '<leader>bb', '<cmd>buffer #<cr>', { desc = 'Last used buffer' })
vim.keymap.set('n', '<leader>bj', '<cmd>BufferLinePick<cr>', { desc = 'Chose buffer by letter' })
vim.keymap.set('n', '<leader>bd', close_buffer, { desc = 'Close buffer' })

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

-- Mason: åpne med :Mason for å installere/oppdatere verktøy
require('mason').setup({})

vim.lsp.config('basedpyright', {
  handlers = { ['textDocument/inlayHint'] = require('python_literal_hints').on_hints },
})

-- mason-lspconfig: aktiver automatisk LSP-servere som er installert via Mason
require('mason-lspconfig').setup({
  ensure_installed = { 'basedpyright', 'ruff' },
  automatic_enable = true,
})

-- Formater Python-filer før de skrives til disk. Ruff leser prosjektets pyproject.toml.
vim.api.nvim_create_autocmd('BufWritePre', {
  group = vim.api.nvim_create_augroup('KevinVimRuffFormat', { clear = true }),
  callback = function(event)
    if vim.bo[event.buf].filetype ~= 'python' or vim.bo[event.buf].buftype ~= '' then return end
    local ruff = vim.lsp.get_clients({ bufnr = event.buf, name = 'ruff', method = 'textDocument/formatting' })[1]
    if ruff then
      vim.lsp.buf.format({ bufnr = event.buf, id = ruff.id, async = false, timeout_ms = 2000 })
    end
  end,
})

-- Vis utledede typer som grå hint i Python-filer.
vim.api.nvim_create_autocmd('LspAttach', {
  callback = function(event)
    if vim.bo[event.buf].filetype ~= 'python' then return end
    local client = vim.lsp.get_client_by_id(event.data.client_id)
    if client and client:supports_method('textDocument/inlayHint', event.buf) then
      vim.lsp.inlay_hint.enable(true, { bufnr = event.buf })
    end
  end,
})

-- Diagnostikk: vis varslinger som virtuell tekst inline (som kommentarer),
-- pluss tegn i signkolonnen, understreking og popup ved hover
vim.diagnostic.config({
  virtual_text = true,
  signs = true,
  underline = true,
  update_in_insert = false,
  severity_sort = true,
  float = { border = 'rounded', source = true },
})

-- Autopairs: skriver du ( får du () med cursor i midten
require('nvim-autopairs').setup({})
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

-- Jupynvim henter riktig backend første gang en notebook åpnes.
require('jupynvim').setup({ image_renderer = 'placeholder' })

-- Iron.nvim: REPL-integrasjon
require('iron').setup({
  config = {
    scratch_repl = true, -- gjenbruk REPL per buffer
    repl_open_cmd = require('iron.view').bottom(40), -- REPL-vindu nederst
    repl_definition = {
      python = { command = { 'python3' } },
      lua = { command = { 'lua' } },
    },
  },
  keymaps = {
    toggle_repl = '<leader>rt', -- space r t: åpne/skjul REPL-panelet
    restart_repl = '<leader>rR', -- space r R: restart REPL
    exit = '<leader>rq', -- space r q: avslutt REPL
    send_motion = '<leader>rc', -- space r c + bevegelse (f.eks. r c i p)
    visual_send = '<leader>re', -- space r e: kjør markert tekst
    send_line = '<leader>rl', -- space r l: kjør linjen du står på
    send_file = '<leader>rf', -- space r f: kjør hele filen
    cr = '<leader>r<cr>', -- send CR til REPL
    interrupt = '<leader>r<space>', -- avbryt kjørende kode
    clear = '<leader>rx', -- tøm REPL-vinduet
  },
  highlight = { italic = true },
  ignore_blank_lines = true,
})

-- Which-key: viser popup med tilgjengelige kommandoer etter space
require('which-key').setup({
  win = {
    col = math.huge, -- popup på høyre side (ikke bunnen)
    row = 0, -- øverst til høyre
    border = 'rounded',
  },
  spec = {
    { '<leader>b', group = 'Buffers' },
    { '<leader>r', group = 'REPL (iron.nvim)' },
    { '<leader>g', group = 'Git' },
    { '<leader>gh', group = 'GitHub' },
    { '<leader>e', group = 'Fileexplorer' },
    { '<leader>h', desc = 'Fileexplorer at (~)' },
    { '<leader>w', desc = 'Save file' },
    { '<leader>q', desc = 'Close window' },
  },
})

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
        { icon = ' ', key = 'e', desc = 'Filutforsker', action = ':Neotree toggle' },
        { icon = ' ', key = 'h', desc = 'Hjemmemappe (~)', action = ":lua require('neo-tree.command').execute({ toggle = true, dir = vim.fn.expand('~') })" },
        { icon = ' ', key = 'n', desc = 'Ny fil', action = ':enew' },
        { icon = ' ', key = 'q', desc = 'Avslutt', action = ':qa' },
      },
    },
  },
})

-- Logo-farge: catppuccin-blå, samme som LazyVim bruker nå
vim.api.nvim_set_hl(0, 'SnacksDashboardHeader', { fg = '#89b4fa' })
