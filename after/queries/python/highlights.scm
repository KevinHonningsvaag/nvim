;; extends

; string_start inneholder både prefikset og ett eller tre anførselstegn.
((string_start) @string.special.prefix
  (#lua-match? @string.special.prefix "^[fFrRbBuUtT]+[\"']$")
  (#offset! @string.special.prefix 0 0 0 -1)
  (#set! priority 120))

((string_start) @string.special.prefix
  (#lua-match? @string.special.prefix "^[fFrRbBuUtT]+[\"'][\"'][\"']$")
  (#offset! @string.special.prefix 0 0 0 -3)
  (#set! priority 120))
