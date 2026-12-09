-- Lager highlight-grupper ved behov ut fra fargene i temaet som er aktivt.
-- Da følger statuslinja og tablinja med når fargeskjemaet byttes, og de
-- er ikke bundet til catppuccin.
local M = {}
local made = {}

-- spec er "Gruppe" eller "Gruppe:attributt", f.eks. "Normal:bg".
function M.color(spec, default)
  local group, key = spec:match('^(.+):(%a+)$')
  return vim.api.nvim_get_hl(0, { name = group or spec, link = false })[key or default]
end

-- Blander fargen `a` inn i `b` med andel `alpha` (0–1). Farger er tall (0xRRGGBB).
function M.blend(a, b, alpha)
  if not a or not b then return a or b end
  local result = 0
  for shift = 16, 0, -8 do
    local x, y = bit.band(bit.rshift(a, shift), 0xff), bit.band(bit.rshift(b, shift), 0xff)
    result = result + bit.lshift(math.floor(x * alpha + y * (1 - alpha) + 0.5), shift)
  end
  return result
end

-- Gruppe `Kevin_<key>` bygd av `build()` første gang den trengs (og etter fargebytte).
function M.group(key, build)
  local name = ('Kevin_' .. key):gsub('[^%w_]', '_')
  if not made[name] then
    vim.api.nvim_set_hl(0, name, build())
    made[name] = true
  end
  return name
end

-- Gruppe med forgrunnen til `fg` og bakgrunnen til `bg`.
function M.mix(fg, bg, bold)
  return M.group(('%s_on_%s%s'):format(fg, bg, bold and '_bold' or ''), function()
    return { fg = M.color(fg, 'fg'), bg = M.color(bg, 'bg'), bold = bold }
  end)
end

vim.api.nvim_create_autocmd('ColorScheme', {
  group = vim.api.nvim_create_augroup('KevinVimHighlight', { clear = true }),
  callback = function() made = {} end,
})

return M
