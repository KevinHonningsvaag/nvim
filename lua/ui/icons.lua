-- Filikoner (Nerd Font) for utforskeren, søket, statuslinja og tablinja.
-- Glyfer og farger er hentet fra nvim-web-devicons (MIT) for filtypene som er i
-- bruk her. Mangler en filtype: legg den til i `extensions` eller `filenames`.
--
--   local icon, group = require('ui.icons').get('main.rs')  -- '', 'KevinIcon_rs'
local M = {}

-- Hele filnavn (små bokstaver) går foran endelsen.
local filenames = {
  [".bashrc"] = { "", "#89E051" },
  [".ds_store"] = { "", "#41535B" },
  [".env"] = { "", "#FAF743" },
  [".gitattributes"] = { "", "#F54D27" },
  [".gitconfig"] = { "", "#F54D27" },
  [".gitignore"] = { "", "#F54D27" },
  [".gitmodules"] = { "", "#F54D27" },
  [".zshrc"] = { "", "#89E051" },
  ["cargo.lock"] = { "", "#DEA584" },
  ["cargo.toml"] = { "", "#DEA584" },
  ["docker-compose.yml"] = { "󰡨", "#458EE6" },
  ["dockerfile"] = { "󰡨", "#458EE6" },
  ["flake.nix"] = { "", "#7EBAE4" },
  ["gemfile"] = { "", "#701516" },
  ["go.mod"] = { "", "#00ADD8" },
  ["justfile"] = { "", "#6D8086" },
  ["license"] = { "", "#D0BF41" },
  ["makefile"] = { "", "#6D8086" },
  ["package-lock.json"] = { "", "#7A0D21" },
  ["package.json"] = { "", "#E8274B" },
  ["pyproject.toml"] = { "", "#FFBC03" },
  ["readme.md"] = { "󰂺", "#EDEDED" },
  ["requirements.txt"] = { "", "#FFBC03" },
  ["tsconfig.json"] = { "", "#519ABA" },
  ["uv.lock"] = { "", "#FFBC03" },
}

local extensions = {
  ["bash"] = { "", "#89E051" },
  ["c"] = { "", "#599EFF" },
  ["cfg"] = { "", "#6D8086" },
  ["conf"] = { "", "#6D8086" },
  ["cpp"] = { "", "#519ABA" },
  ["cs"] = { "󰌛", "#596706" },
  ["css"] = { "", "#663399" },
  ["csv"] = { "", "#89E051" },
  ["dart"] = { "", "#03589C" },
  ["diff"] = { "", "#41535B" },
  ["env"] = { "", "#FAF743" },
  ["ex"] = { "", "#B88CD9" },
  ["fish"] = { "", "#4D5A5E" },
  ["gif"] = { "", "#A074C4" },
  ["go"] = { "", "#00ADD8" },
  ["graphql"] = { "", "#E535AB" },
  ["gz"] = { "", "#ECA517" },
  ["h"] = { "", "#A074C4" },
  ["hpp"] = { "", "#A074C4" },
  ["hs"] = { "", "#A074C4" },
  ["html"] = { "", "#E44D26" },
  ["ico"] = { "", "#CBCB41" },
  ["ini"] = { "", "#6D8086" },
  ["ipynb"] = { "", "#F57D01" },
  ["java"] = { "", "#CC3E44" },
  ["jl"] = { "", "#A270BA" },
  ["jpeg"] = { "", "#A074C4" },
  ["jpg"] = { "", "#A074C4" },
  ["js"] = { "", "#CBCB41" },
  ["json"] = { "", "#CBCB41" },
  ["jsonc"] = { "", "#CBCB41" },
  ["jsx"] = { "", "#20C2E3" },
  ["kt"] = { "", "#7F52FF" },
  ["lock"] = { "", "#BBBBBB" },
  ["log"] = { "󰌱", "#DDDDDD" },
  ["lua"] = { "", "#51A0CF" },
  ["md"] = { "", "#DDDDDD" },
  ["mjs"] = { "", "#F1E05A" },
  ["ml"] = { "", "#E37933" },
  ["mov"] = { "", "#FD971F" },
  ["mp3"] = { "", "#00AFFF" },
  ["mp4"] = { "", "#FD971F" },
  ["nix"] = { "", "#7EBAE4" },
  ["otf"] = { "", "#ECECEC" },
  ["patch"] = { "", "#41535B" },
  ["pdf"] = { "", "#B30B00" },
  ["php"] = { "", "#A074C4" },
  ["plist"] = { "󰗀", "#E37933" },
  ["png"] = { "", "#A074C4" },
  ["py"] = { "", "#FFBC03" },
  ["pyi"] = { "", "#FFBC03" },
  ["r"] = { "󰟔", "#2266BA" },
  ["rb"] = { "", "#701516" },
  ["rs"] = { "", "#DEA584" },
  ["scm"] = { "󰘧", "#EEEEEE" },
  ["scss"] = { "", "#F55385" },
  ["sh"] = { "", "#4D5A5E" },
  ["sql"] = { "", "#DAD8D8" },
  ["svelte"] = { "", "#FF3E00" },
  ["svg"] = { "󰜡", "#FFB13B" },
  ["swift"] = { "", "#E37933" },
  ["tar"] = { "", "#ECA517" },
  ["tex"] = { "", "#3D6117" },
  ["toml"] = { "", "#9C4221" },
  ["ts"] = { "", "#519ABA" },
  ["tsx"] = { "", "#1354BF" },
  ["ttf"] = { "", "#ECECEC" },
  ["txt"] = { "󰈙", "#89E051" },
  ["typ"] = { "", "#0DBCC0" },
  ["vim"] = { "", "#019833" },
  ["vue"] = { "", "#8DC149" },
  ["wav"] = { "", "#00AFFF" },
  ["webp"] = { "", "#A074C4" },
  ["woff"] = { "", "#ECECEC" },
  ["woff2"] = { "", "#ECECEC" },
  ["xml"] = { "󰗀", "#E37933" },
  ["yaml"] = { "", "#D70000" },
  ["yml"] = { "", "#D70000" },
  ["zig"] = { "", "#F69A1B" },
  ["zip"] = { "", "#ECA517" },
  ["zsh"] = { "", "#89E051" },
}

local default = { "", "#6D8086" }

local function group(key, color)
  local name = 'KevinIcon_' .. key:gsub('[^%w]', '_')
  if vim.fn.hlexists(name) == 0 or vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = name })) then
    vim.api.nvim_set_hl(0, name, { fg = color })
  end
  return name
end

-- Ikonet og highlight-gruppen for et filnavn (ikke sti). Ukjente filer får standardikonet.
function M.get(name)
  local lower = name:lower()
  local entry, key = filenames[lower], lower
  if not entry then
    local extension = lower:match('%.([^.]+)$')
    entry, key = extension and extensions[extension], extension
  end
  if not entry then entry, key = default, 'default' end
  return entry[1], group(key, entry[2])
end

-- Ikoner for completion-typer (LSP CompletionItemKind), samme som blink.cmp brukte.
M.kinds = {
  Class = "󱡠",
  Color = "󰏘",
  Constant = "󰏿",
  Constructor = "󰒓",
  Enum = "󰦨",
  EnumMember = "󰦨",
  Event = "󱐋",
  Field = "󰜢",
  File = "󰈔",
  Folder = "󰉋",
  Function = "󰊕",
  Interface = "󱡠",
  Keyword = "󰻾",
  Method = "󰊕",
  Module = "󰅩",
  Operator = "󰪚",
  Property = "󰖷",
  Reference = "󰬲",
  Snippet = "󱄽",
  Struct = "󱡠",
  Text = "󰉿",
  TypeParameter = "󰬛",
  Unit = "󰪚",
  Value = "󰦨",
  Variable = "󰆦",
}

return M
