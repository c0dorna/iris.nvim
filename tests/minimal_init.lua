-- Minimal init for the test suite.
-- Put plenary somewhere findable, either through `PLENARY_PATH` or by letting
-- the fallbacks below pick up a local lazy.nvim or packer install.

-- Built with `table.insert` rather than as a literal: `vim.env.PLENARY_PATH` is
-- nil when unset, and a nil in an array literal makes `ipairs` stop at index 1.
local candidates = {}

if vim.env.PLENARY_PATH ~= nil and vim.env.PLENARY_PATH ~= '' then
  table.insert(candidates, vim.env.PLENARY_PATH)
end

vim.list_extend(candidates, {
  '.deps/plenary.nvim',
  vim.fn.stdpath('data') .. '/lazy/plenary.nvim',
  vim.fn.stdpath('data') .. '/site/pack/packer/start/plenary.nvim',
})

local plenary
for _, candidate in ipairs(candidates) do
  local path = vim.fn.expand(candidate)
  if vim.fn.isdirectory(path) == 1 then
    plenary = path
    break
  end
end

if plenary == nil then
  error('plenary.nvim not found. Run `make deps` or set PLENARY_PATH.')
end

vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.opt.runtimepath:prepend(plenary)

vim.opt.swapfile = false
vim.o.termguicolors = true

-- `--noplugin` keeps the rest of the environment out of the way, but it also
-- skips plenary's own plugin file, which is where `PlenaryBustedDirectory` and
-- `PlenaryBustedFile` are defined.
vim.cmd('runtime plugin/plenary.vim')

require('plenary.busted')
