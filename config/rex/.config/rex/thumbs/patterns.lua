-- Patterns of my own, on top of rex-thumbs' built-in ones (matcher.lua):
-- the @thumbs-regexp-N of tmux.conf, as Lua patterns. word: no word
-- character may touch the match on either side.
return {
  -- JWT (header.payload.signature), @thumbs-regexp-1
  { pat = "eyJ[%w_%-]+%.eyJ[%w_%-]+%.[%w_%-]+", lit = "eyJ", word = true },
  -- p123456-e123456 (5 to 8 digits each), @thumbs-regexp-2
  { pat = "p%d%d%d%d%d%d?%d?%d?%-e%d%d%d%d%d%d?%d?%d?", lit = "-e", word = true },
}
