" vim-airline theme for iris.nvim
"
" iris is not a colorscheme: it transforms whatever colours are already loaded.
" So this takes the palette of the theme that was active before iris and pushes
" it through the same effect stack that colours the rest of the editor. The
" pristine palette is cached on the Lua side, so reapplying never compounds.
" See `lua/iris/integrations/airline.lua`.

if !has('nvim')
  echohl ErrorMsg
  echomsg 'iris.nvim airline theme requires Neovim'
  echohl None
  finish
endif

call luaeval("require('iris.integrations.airline').apply()")
