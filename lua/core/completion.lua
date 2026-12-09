-- Completion med Neovims innebygde motor (erstatter blink.cmp):
--   'autocomplete'  menyen vises mens du skriver, fra kildene i 'complete':
--                   LSP (via omnifunc) og filstier; uten LSP ord fra bufferne og filstier
--   fuzzy           innebygd fuzzy-matching og sortering ('completeopt' fuzzy)
--                   bare forslagslista, uten dokumentasjonsvindu (ingen 'popup')
--   LSP             forslag også rett etter triggertegn som . og :, snippets og
--                   auto-import ved godkjenning (vim.lsp.completion)
--   kommandolinja   forslag mens du skriver : (wildtrigger)
--
-- Taster i insert mode:
--   <Tab>/<CR>  godta valgt forslag (det første hvis ingen er valgt)
--   <Tab>       ellers: neste felt i en snippet
--   <S-Tab>     forrige felt i en snippet
--   <C-n>/<C-p>, piltaster  bla   <C-e> lukk   <C-Space> vis   <C-k> signaturhjelp
local M = {}
local api = vim.api
local icons = require('ui.icons')

-- Buffere uten automatisk completion: søkefeltet i ui/search.lua og prompt-buffere.
local disabled_filetypes = { ['kevinsearch-prompt'] = true }

local kind_names = {}
for name, number in pairs(vim.lsp.protocol.CompletionItemKind) do
  if type(name) == 'string' then kind_names[number] = name end
end

-- Lengste beskrivelse til høyre i menyen (som blink.cmp). ty legger hele
-- funksjonssignaturen der, opptil flere hundre tegn.
local MAX_DESCRIPTION = 30

local function shorten(text)
  text = text:gsub('%s+', ' ')
  if vim.fn.strchars(text) <= MAX_DESCRIPTION then return text end
  return vim.fn.strcharpart(text, 0, MAX_DESCRIPTION - 1) .. '…'
end

-- LSP-forslag: ikon og farge for typen, etiketten uten parameterliste, og bare den
-- korte beskrivelsen til høyre, avkortet (serverens `detail` er ofte en hel signatur).
local function convert(item)
  local kind = kind_names[item.kind] or 'Text'
  return {
    abbr = item.label:gsub('%b()', ''),
    kind = (icons.kinds[kind] or '') .. ' ' .. kind,
    kind_hlgroup = 'KevinCmpKind' .. kind,
    menu = shorten(vim.tbl_get(item, 'labelDetails', 'description') or ''),
  }
end

-- Rangering av LSP-forslag, i nivåer:
--   1. starter med det du har skrevet (samme store/små bokstaver)
--   2. starter med det, uavhengig av store/små bokstaver
--   3. andre fuzzy-treff
-- Innenfor et nivå: serverens sortText (lokale variabler, relevans), så fuzzy-score,
-- så korteste ord. Neovim bruker ellers bare sortText når serveren melder at lista
-- er ufullstendig (isIncomplete), som ty gjør.
local typed_key, typed = nil, ''

local function current_typed()
  local key = vim.b.changedtick .. ':' .. api.nvim_win_get_cursor(0)[2]
  if key ~= typed_key then
    local line, col = api.nvim_get_current_line(), api.nvim_win_get_cursor(0)[2]
    typed_key, typed = key, line:sub(1, col):match('[%w_]*$')
  end
  return typed
end

local function level(word, prefix)
  if prefix == '' then return 1 end
  if vim.startswith(word, prefix) then return 1 end
  if vim.startswith(word:lower(), prefix:lower()) then return 2 end
  return 3
end

local function compare(a, b)
  local prefix = current_typed()
  local level_a, level_b = level(a.word, prefix), level(b.word, prefix)
  if level_a ~= level_b then return level_a < level_b end
  local item_a = vim.tbl_get(a, 'user_data', 'nvim', 'lsp', 'completion_item') or {}
  local item_b = vim.tbl_get(b, 'user_data', 'nvim', 'lsp', 'completion_item') or {}
  local text_a, text_b = item_a.sortText or item_a.label or a.word, item_b.sortText or item_b.label or b.word
  if text_a ~= text_b then return text_a < text_b end
  local score_a, score_b = a._fuzzy_score or 0, b._fuzzy_score or 0
  if score_a ~= score_b then return score_a > score_b end
  return #a.word < #b.word
end

-- Kilder for automatisk completion. Med LSP kommer forslagene derfra (som i
-- blink.cmp, der bufferord bare var reserve); uten LSP brukes ord fra bufferne.
local PATH_SOURCE = "Fv:lua.require'core.completion'.path"
local sources = { lsp = 'o,' .. PATH_SOURCE, plain = '.^10,w^5,b^5,' .. PATH_SOURCE }

-- Filstier: aktiv når teksten foran markøren inneholder /, f.eks. ./, ~/ eller src/.
-- Relative stier regnes fra mappa til fila (eller arbeidsmappa).
local path_dir -- mappa fra første kall (findstart), brukt i det andre

function M.path(findstart, base)
  if findstart == 1 then
    local line, col = api.nvim_get_current_line(), api.nvim_win_get_cursor(0)[2]
    local token = line:sub(1, col):match('[%w%._%-~/]*$')
    local slash = token:match('^.*()/')
    if not slash then return -3 end -- ingen sti: denne kilden står over
    local dir = token:sub(1, slash)
    if dir:sub(1, 1) == '/' or dir:sub(1, 1) == '~' then
      path_dir = vim.fs.normalize(dir)
    else
      local name = api.nvim_buf_get_name(0)
      local root = (vim.bo.buftype == '' and name ~= '') and vim.fs.dirname(name) or vim.fn.getcwd()
      path_dir = vim.fs.normalize(vim.fs.joinpath(root, dir))
    end
    return col - #token + slash
  end
  local items = {}
  if not path_dir or vim.fn.isdirectory(path_dir) == 0 then return items end
  for name, kind in vim.fs.dir(path_dir) do
    if vim.startswith(name, base) and (base:sub(1, 1) == '.' or name:sub(1, 1) ~= '.') then
      local directory = kind == 'directory' or (kind == 'link' and vim.fn.isdirectory(vim.fs.joinpath(path_dir, name)) == 1)
      local type = directory and 'Folder' or 'File'
      table.insert(items, {
        word = name .. (directory and '/' or ''),
        kind = icons.kinds[type] .. ' ' .. type,
        kind_hlgroup = 'KevinCmpKind' .. type,
        menu = '[Path]',
      })
    end
  end
  return items
end

-- Funksjoner og metoder får () når forslaget godtas, med markøren mellom.
local callable = { Function = true, Method = true, Constructor = true }

local function add_brackets()
  local item = vim.v.completed_item
  local lsp = item and item.user_data and type(item.user_data) == 'table' and item.user_data.nvim
    and item.user_data.nvim.lsp and item.user_data.nvim.lsp.completion_item
  if not lsp or not callable[kind_names[lsp.kind]] then return end
  -- Etter at vim.lsp.completion har satt inn tekst eller ekspandert snippets.
  vim.schedule(function()
    if not api.nvim_get_mode().mode:match('^i') or vim.snippet.active() then return end
    local line, col = api.nvim_get_current_line(), api.nvim_win_get_cursor(0)[2]
    local prev, next = line:sub(col, col), line:sub(col + 1, col + 1)
    if prev == '(' or prev == ')' or next == '(' then return end
    api.nvim_feedkeys(vim.keycode('()<C-g>U<Left>'), 'n', false)
  end)
end

local function accept()
  return vim.fn.complete_info({ 'selected' }).selected == -1 and '<C-n><C-y>' or '<C-y>'
end

function M.setup()
  vim.o.autocomplete = true
  vim.o.complete = sources.plain
  vim.o.completeopt = 'menuone,noselect,fuzzy'
  vim.o.pumheight = 10
  vim.o.pummaxwidth = 60

  local group = api.nvim_create_augroup('KevinVimCompletion', { clear = true })
  api.nvim_create_autocmd('LspAttach', {
    group = group,
    callback = function(event)
      local client = vim.lsp.get_client_by_id(event.data.client_id)
      if client and client:supports_method('textDocument/completion', event.buf) then
        vim.lsp.completion.enable(true, client.id, event.buf, { autotrigger = true, convert = convert, cmp = compare })
        vim.bo[event.buf].complete = sources.lsp
        -- 'o' i 'complete' bruker omnifunc; filtype-plugins (f.eks. Lua) setter sin egen.
        vim.bo[event.buf].omnifunc = 'v:lua.vim.lsp.omnifunc'
      end
    end,
  })
  api.nvim_create_autocmd('LspDetach', {
    group = group,
    callback = function(event)
      -- Siste server med completion borte: tilbake til bufferord.
      vim.schedule(function()
        if not api.nvim_buf_is_valid(event.buf) then return end
        if #vim.lsp.get_clients({ bufnr = event.buf, method = 'textDocument/completion' }) == 0 then
          vim.bo[event.buf].complete = sources.plain
        end
      end)
    end,
  })
  api.nvim_create_autocmd('FileType', {
    group = group,
    callback = function(event)
      if disabled_filetypes[event.match] or vim.bo[event.buf].buftype == 'prompt' then
        vim.bo[event.buf].autocomplete = false
      end
    end,
  })
  -- 'autocomplete' viser ellers menyen straks du går inn i insert mode med et ord
  -- foran markøren (i/a midt i et ord). Sett den på pause til du skriver noe.
  api.nvim_create_autocmd('InsertEnter', {
    group = group,
    callback = function(event)
      -- Faktisk verdi: vim.bo gir nil når bufferen ikke har en egen (global-lokal opsjon).
      if vim.api.nvim_get_option_value('autocomplete', {}) then
        vim.b[event.buf].kevin_autocomplete_paused = true
        vim.bo[event.buf].autocomplete = false
      end
    end,
  })
  api.nvim_create_autocmd({ 'InsertCharPre', 'InsertLeave' }, {
    group = group,
    callback = function(event)
      if vim.b[event.buf].kevin_autocomplete_paused then
        vim.b[event.buf].kevin_autocomplete_paused = nil
        vim.bo[event.buf].autocomplete = true
      end
    end,
  })
  api.nvim_create_autocmd('CompleteDone', {
    group = group,
    callback = function()
      if vim.v.event.reason == 'accept' then add_brackets() end
    end,
  })

  -- Kommandolinja: forslag mens du skriver ':', piltastene blar fortsatt i historikken.
  vim.o.wildmode = 'noselect:lastused,full'
  vim.o.wildoptions = 'pum'
  api.nvim_create_autocmd('CmdlineChanged', {
    group = group,
    pattern = ':',
    callback = function() vim.fn.wildtrigger() end,
  })
  vim.keymap.set('c', '<Up>', function() return vim.fn.wildmenumode() == 1 and '<C-e><Up>' or '<Up>' end, { expr = true })
  vim.keymap.set('c', '<Down>', function() return vim.fn.wildmenumode() == 1 and '<C-e><Down>' or '<Down>' end, { expr = true })

  local function map(lhs, rhs, desc)
    vim.keymap.set('i', lhs, rhs, { expr = true, desc = desc })
  end
  map('<Tab>', function()
    if vim.fn.pumvisible() == 1 then return accept() end
    if vim.snippet.active({ direction = 1 }) then return '<Cmd>lua vim.snippet.jump(1)<CR>' end
    return '<Tab>'
  end, 'Accept completion / next snippet field')
  map('<S-Tab>', function()
    if vim.snippet.active({ direction = -1 }) then return '<Cmd>lua vim.snippet.jump(-1)<CR>' end
    return '<S-Tab>'
  end, 'Previous snippet field')
  map('<CR>', function()
    if vim.fn.pumvisible() == 1 then return accept() end
    return require('core.autopairs').enter()
  end, 'Accept completion / newline')
  map('<C-Space>', function()
    if #vim.lsp.get_clients({ bufnr = 0, method = 'textDocument/completion' }) > 0 then
      return '<Cmd>lua vim.lsp.completion.get()<CR>'
    end
    return '<C-n>'
  end, 'Show completion')
  vim.keymap.set('i', '<C-k>', vim.lsp.buf.signature_help, { desc = 'Signature help' })
end

return M
