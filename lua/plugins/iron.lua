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
