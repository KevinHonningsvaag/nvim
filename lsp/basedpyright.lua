return {
  handlers = { ['textDocument/inlayHint'] = require('languages.python.literal_hints').on_hints },
}
