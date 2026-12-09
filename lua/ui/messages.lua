-- Meldinger og kommandolinje med Neovims innebygde ui2 (erstatter noice):
--   meldinger, varsler (vim.notify) og LSP-fremdrift vises som popup nede i høyre
--   hjørne og forsvinner av seg selv; kommandolinja (: / ?) vises midt på skjermen.
--   g<  viser tidligere meldinger
-- ui2 er eksperimentell i Neovim 0.12.
local M = {}
local api = vim.api

-- LSP-fremdrift ("indexing…") som progress-meldinger, én per server og oppgave.
local function lsp_progress()
  api.nvim_create_autocmd('LspProgress', {
    group = api.nvim_create_augroup('KevinVimLspProgress', { clear = true }),
    callback = function(event)
      local client = vim.lsp.get_client_by_id(event.data.client_id)
      local value = event.data.params and event.data.params.value
      if not client or type(value) ~= 'table' then return end
      local done = value.kind == 'end'
      local message = value.message ~= '' and value.message or nil
      local text = message or (done and 'done') or ''
      api.nvim_echo({ { (value.title and (value.title .. ': ') or '') .. text } }, false, {
        kind = 'progress',
        id = ('kevinvim.lsp.%d.%s'):format(client.id, tostring(event.data.params.token)),
        source = client.name,
        title = client.name,
        status = done and 'success' or 'running',
        percent = value.percentage,
      })
    end,
  })
end

-- Kommandolinja midt på skjermen med ramme mens du skriver (som noice hadde), og
-- tilbake nederst etterpå, der vinduet også viser modus og søketeller. ui2 endrer
-- bare høyden underveis, så posisjonen står til CmdlineLeave.
local WIDTH = 60
local titles = { [':'] = ' Cmdline ', ['/'] = ' Search ', ['?'] = ' Search ', ['='] = ' Expression ' }

local function center_cmdline()
  local ui = require('vim._core.ui2')
  -- ui2 lar en kjørt kommando stå igjen nederst og tømmer bare ved avbrudd.
  -- Tøm alltid (meldinger og søketeller kommer etterpå og vises som før).
  local hide = ui.cmd.cmdline_hide
  ui.cmd.cmdline_hide = function(level) return hide(level, true) end
  local group = api.nvim_create_augroup('KevinVimCmdline', { clear = true })
  api.nvim_create_autocmd('CmdlineEnter', {
    group = group,
    callback = function()
      local win = ui.wins.cmd
      if not (win and api.nvim_win_is_valid(win)) then return end
      local width = math.min(WIDTH, vim.o.columns - 4)
      api.nvim_win_set_config(win, {
        relative = 'editor',
        row = math.floor((vim.o.lines - 3) / 2),
        col = math.floor((vim.o.columns - width - 2) / 2),
        width = width,
        border = 'rounded',
        title = titles[vim.fn.getcmdtype()] or ' Input ',
        title_pos = 'left',
      })
      vim.wo[win].winhighlight = 'Normal:NormalFloat,FloatBorder:FloatBorder,FloatTitle:FloatTitle'
    end,
  })
  api.nvim_create_autocmd('CmdlineLeave', {
    group = group,
    callback = function()
      local win = ui.wins.cmd
      if not (win and api.nvim_win_is_valid(win)) then return end
      -- Samme plassering som ui2 lager vinduet med: nederst, over hele bredden.
      api.nvim_win_set_config(win, { relative = 'laststatus', row = 1, col = 0, width = 10000, border = 'none' })
      vim.wo[win].winhighlight = ''
    end,
  })
end

function M.setup()
  require('vim._core.ui2').enable({
    msg = {
      target = 'msg',
      -- Søketelleren ([3/12]) i kommandolinja, ellers en popup for hver n.
      targets = { search_count = 'cmd' },
    },
  })
  center_cmdline()
  lsp_progress()
end

return M
