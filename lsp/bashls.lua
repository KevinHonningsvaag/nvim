-- bash-language-server for sh/bash. Bruker shellcheck til lint når den er installert.
-- Installer: brew install bash-language-server shellcheck
return {
  cmd = { 'bash-language-server', 'start' },
  filetypes = { 'bash', 'sh' },
  root_markers = { '.git' },
}
