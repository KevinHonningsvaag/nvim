# config_nvim (KevinVim)

Neovim-konfigurasjon på vei mot et eget vim-produkt i Rust og Python. Fase 1 er
Neovim uten tredjeparts-plugins: pluginene byttes ut én etter én med egen Lua og
en Rust-sidecar (`rust/`). `:Tools` inne i Neovim viser hvilke språkverktøy som
er installert.

## Avhengigheter

### Påkrevd

| Verktøy | Hvorfor | Installer (macOS) |
|---|---|---|
| Neovim **0.12+** | `vim.pack`, `lsp/`-mappa og `PackChanged` finnes først i 0.12 | `brew install neovim` |
| git | `vim.pack` laster ned plugins; tree-sitter-grammatikker; fugitive, gitsigns og GitHub-panelet | følger med Xcode CLT |
| C-kompilator (`cc`) | kompilerer tree-sitter-parsere | `xcode-select --install` |
| Rust (`cargo`) | bygger Rust-sidecaren (filutforsker, søk, tree-sitter) | [rustup.rs](https://rustup.rs) |
| Nerd Font | ikoner i statuslinje, tablinje, utforsker og søk | innebygd i Ghostty, ellers `brew install --cask font-jetbrains-mono-nerd-font` |
| Terminal med truecolor | `termguicolors` og fargene i temaet | Ghostty, kitty, WezTerm, iTerm2 |

Markøren skifter farge etter modus i terminaler som støtter det (Ghostty, kitty,
WezTerm, iTerm2); ellers skifter bare formen.

### Språkservere (LSP)

Konfigurasjonen ligger i `lsp/`, og lista over verktøy i `lua/core/lsp.lua`.
Servere som ikke er installert, startes ikke. `:Tools` viser ✓ eller ✗ med
installasjonskommando.

| Språk | Verktøy | Installer |
|---|---|---|
| Python | ruff (lint og formatering) | `uv tool install ruff` |
| Python | ty (typesjekker, standard) | `uv tool install ty` |
| Python | basedpyright (alternativ, bytt med `:PythonLsp`) | `uv tool install basedpyright` |
| Lua | lua-language-server | `brew install lua-language-server` |
| Rust | rust-analyzer | `rustup component add rust-analyzer` |
| Shell | bash-language-server og shellcheck | `brew install bash-language-server shellcheck` |

`uv` installeres med `brew install uv`.

### Tree-sitter-parsere

Neovim 0.12 har parsere for C, Lua, Markdown, Vim, Vimdoc og Query innebygd.
Python, Rust, Bash, TOML, JSON og YAML bygges av Rust-sidecaren
(`kevinvim_core::treesitter`, med tree-sitter-loader) og installeres i
`~/.local/share/nvim/kevinvim/treesitter/`. Det skjer automatisk i bakgrunnen
første gang Neovim starter, og igjen når revisjonene i `lua/core/treesitter.lua`
endres. Grammatikkene og queriene (fra nvim-treesitter) hentes med git på låste
revisjoner, og parserne kompileres med systemets C-kompilator (`cc`, på macOS fra
Xcode Command Line Tools: `xcode-select --install`). `:Parsers` viser status, og
`:Parsers install` bygger alle på nytt.

### Valgfritt, per funksjon

| Verktøy | Brukes til | Installer |
|---|---|---|
| lazygit | Git-panelet (`<leader>gg`) | `brew install lazygit` |
| gh (innlogget med `gh auth login`) | GitHub-panelet (`<leader>gh`), issues/PR-er og gh.nvim | `brew install gh` |
| uv | `<leader>tut` (pytest) og `<leader>tub` (basedpyright) i bunnterminalen | `brew install uv` |
| python3 | kjøre Python-fila (`<leader>tr`) | følger med macOS / `brew install python` |
| Jupyter-kjerne (`ipykernel` i prosjektets `.venv`) | notebooks (`.ipynb`) via jupynvim | `uv add --dev ipykernel` i prosjektet |
| Terminal med Kitty-grafikk (Ghostty 1.3+ eller kitty) | bilder og plott i notebooks | — |

### Plugins

Installeres automatisk av `vim.pack` første gang Neovim starter (låst i
`nvim-pack-lock.json`). Lista krymper etter hvert som de byttes ut med egen kode.

Fargetemaet er eget (`colors/kevinvim.lua`, Catppuccin Mocha-paletten).

| Plugin | Brukes til |
|---|---|
| vim-fugitive | `:Git` |
| gitsigns.nvim | git-endringer i margen, diff og blame |
| litee.nvim, gh.nvim | pull requests og kodegjennomgang |
| iron.nvim | REPL |
| jupynvim | Jupyter-notebooks (laster ned sin egen backend første gang) |

### Alt på en gang (macOS)

```sh
brew install neovim git uv lazygit gh lua-language-server bash-language-server shellcheck
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
rustup component add rust-analyzer
uv tool install ruff
uv tool install ty
uv tool install basedpyright
gh auth login
```
