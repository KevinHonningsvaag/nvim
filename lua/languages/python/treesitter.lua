local M = {}
local shared_site = vim.fs.joinpath(vim.fs.dirname(vim.fn.stdpath('data')), 'nvim', 'site')

function M.load_parser()
  if vim.treesitter.language.add('python') then return true end
  local parser = vim.fs.joinpath(shared_site, 'parser', 'python.so')
  return vim.fn.filereadable(parser) == 1 and vim.treesitter.language.add('python', { path = parser })
end

function M.setup()
  -- Bruk LazyVims grunnregler hvis KevinVim bare har sin egen prefiksregel.
  local local_query = vim.fs.joinpath(vim.fn.stdpath('config'), 'after/queries/python/highlights.scm')
  local files = vim.treesitter.query.get_files('python', 'highlights')
  if #files == 1 and files[1] == local_query then
    local base = vim.fs.joinpath(shared_site, 'queries/python/highlights.scm')
    if vim.fn.filereadable(base) ~= 1 then return end
    vim.treesitter.query.set('python', 'highlights', ';; extends\n' .. table.concat(vim.fn.readfile(base), '\n'))
  end

  vim.api.nvim_create_autocmd('FileType', {
    pattern = 'python',
    callback = function(event)
      if vim.bo[event.buf].buftype == '' and M.load_parser() then
        vim.treesitter.start(event.buf, 'python')
      end
    end,
  })
end

return M
