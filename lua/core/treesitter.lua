-- Tree-sitter-parsere: bygges av Rust-sidecaren (kevinvim_core::treesitter) og
-- installeres i stdpath('data')/kevinvim/treesitter, som legges først i runtimepath.
--
--   parser/<språk>.so  queries/<språk>/*.scm  parser-info/<språk>.revision
--
-- Parserne hentes fra grammatikkens repo, og queriene (fargelegging, innrykk,
-- folding) fra nvim-treesitter, begge på låste revisjoner. Manglende eller
-- utdaterte parsere installeres i bakgrunnen ved oppstart. Tree-sitter startes
-- for alle filtyper med en installert parser.
--
--   :Parsers           status for hver parser
--   :Parsers install   bygg alle på nytt
--
-- Neovim har selv parsere for c, lua, markdown, query, vim og vimdoc.
-- Nytt språk: legg det til i `M.parsers` (grammatikken må ha src/parser.c i repoet).
local M = {}
local api = vim.api

M.queries = {
  url = 'https://github.com/nvim-treesitter/nvim-treesitter',
  revision = '60c0f468de3e636fa660a419d537e8033aca4e39',
  path = 'runtime/queries',
}

M.parsers = {
  python = { url = 'https://github.com/tree-sitter/tree-sitter-python', revision = 'v0.25.0' },
  rust = { url = 'https://github.com/tree-sitter/tree-sitter-rust', revision = '77a3747266f4d621d0757825e6b11edcbf991ca5' },
  bash = { url = 'https://github.com/tree-sitter/tree-sitter-bash', revision = 'a06c2e4415e9bc0346c6b86d401879ffb44058f7' },
  toml = { url = 'https://github.com/tree-sitter-grammars/tree-sitter-toml', revision = '64b56832c2cffe41758f28e05c756a3a98d16f41' },
  json = { url = 'https://github.com/tree-sitter/tree-sitter-json', revision = '254c42a6476413b776221e03982ac8ae159eeb72' },
  yaml = { url = 'https://github.com/tree-sitter-grammars/tree-sitter-yaml', revision = 'a1c4812a73ec5e089de8e441fdea3a921e8d5079' },
}

M.dir = vim.fs.joinpath(vim.fn.stdpath('data'), 'kevinvim', 'treesitter')

local function read(path)
  local file = io.open(path, 'r')
  if not file then return nil end
  local content = file:read('*a')
  file:close()
  return content
end

-- 'installed', 'outdated' (andre revisjoner enn i M.parsers) eller 'missing'.
function M.status(lang)
  if vim.fn.filereadable(vim.fs.joinpath(M.dir, 'parser', lang .. '.so')) == 0 then return 'missing' end
  local revision = read(vim.fs.joinpath(M.dir, 'parser-info', lang .. '.revision'))
  local wanted = M.parsers[lang].revision .. '\n' .. M.queries.revision .. '\n'
  return revision == wanted and 'installed' or 'outdated'
end

-- Språk som har vært lastet i denne økten, bruker den gamle parseren til omstart.
local loaded = {}

local function start(buf, lang)
  if vim.bo[buf].buftype ~= '' or not api.nvim_buf_is_loaded(buf) then return end
  if pcall(vim.treesitter.start, buf, lang) then loaded[lang] = true end
end

local function start_all(lang)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and vim.treesitter.language.get_lang(vim.bo[buf].filetype) == lang then
      start(buf, lang)
    end
  end
end

local running = {}

local function install(lang, done)
  if running[lang] then return end
  running[lang] = true
  local parser = M.parsers[lang]
  require('rust').request('treesitter_install', {
    lang, parser.url, parser.revision, parser.location or '',
    M.queries.url, M.queries.revision, M.queries.path, M.dir,
    tostring(vim.treesitter.minimum_language_version), tostring(vim.treesitter.language_version),
  }, function(err, payload)
    running[lang] = nil
    if not err then
      -- Glem query-filer som ble slått opp før de fantes.
      for name in payload:gmatch('([^%z]+)%.scm') do vim.treesitter.query.get:clear(lang, name) end
      if loaded[lang] then
        vim.notify(('Tree-sitter: %s updated, restart Neovim to use the new parser'):format(lang))
      else
        start_all(lang)
      end
    end
    done(lang, err)
  end)
end

-- Installer `langs` og meld fra én gang når alle er ferdige.
local function install_all(langs)
  if #langs == 0 then return end
  vim.notify('Tree-sitter: installing ' .. table.concat(langs, ', ') .. '…')
  local remaining, failed = #langs, {}
  for _, lang in ipairs(langs) do
    install(lang, function(name, err)
      if err then table.insert(failed, name .. ': ' .. err) end
      remaining = remaining - 1
      if remaining > 0 then return end
      if #failed > 0 then
        vim.notify('Tree-sitter: installation failed\n' .. table.concat(failed, '\n'), vim.log.levels.ERROR)
      else
        vim.notify('Tree-sitter: installed ' .. table.concat(langs, ', '))
      end
    end)
  end
end

local function sorted_langs()
  local langs = vim.tbl_keys(M.parsers)
  table.sort(langs)
  return langs
end

local function show()
  local marks = {
    installed = { '  ✓ ', 'DiagnosticOk' },
    outdated = { '  ↻ ', 'DiagnosticWarn' },
    missing = { '  ✗ ', 'DiagnosticError' },
  }
  local chunks = {}
  for _, lang in ipairs(sorted_langs()) do
    local status = running[lang] and 'installing' or M.status(lang)
    local mark = marks[status] or { '  … ', 'Comment' }
    vim.list_extend(chunks, { mark, { lang }, { '  ' .. status .. ' (' .. M.parsers[lang].revision .. ')\n', 'Comment' } })
  end
  chunks[#chunks][1] = chunks[#chunks][1]:gsub('\n$', '')
  api.nvim_echo(chunks, true, {})
end

function M.setup()
  -- Neovim hopper over runtimepath-mapper som ikke finnes når runtimepath settes,
  -- og ville da ikke se parserne som installeres i denne økten.
  vim.fn.mkdir(M.dir, 'p')
  vim.opt.runtimepath:prepend(M.dir)

  api.nvim_create_autocmd('FileType', {
    group = api.nvim_create_augroup('KevinVimTreesitter', { clear = true }),
    callback = function(event)
      local lang = vim.treesitter.language.get_lang(event.match)
      if lang and M.parsers[lang] and M.status(lang) ~= 'missing' then start(event.buf, lang) end
    end,
  })

  api.nvim_create_user_command('Parsers', function(opts)
    if opts.args == 'install' then
      install_all(sorted_langs())
    else
      show()
    end
  end, { nargs = '?', complete = function() return { 'install' } end, desc = 'Show or reinstall tree-sitter parsers' })

  -- Etter oppstart, så det ikke forsinker åpningen av første fil.
  vim.defer_fn(function()
    install_all(vim.tbl_filter(function(lang) return M.status(lang) ~= 'installed' end, sorted_langs()))
  end, 100)
end

return M
