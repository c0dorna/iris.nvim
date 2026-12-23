if vim.g.loaded_iris then
  return
end
vim.g.loaded_iris = true

local subcommands = { 'enable', 'disable', 'toggle', 'refresh', 'inspect', 'tune', 'apply', 'reset' }

---Applies a parsed command tail, reporting any parse error as one clear line.
---@param tail string
local function apply(tail)
  local parsed, err = require('iris.parse').command(tail)
  if parsed == nil then
    return vim.api.nvim_err_writeln('Iris: ' .. err)
  end
  if require('iris').apply(parsed) ~= nil then
    vim.api.nvim_echo(
      { { ('Iris: applied %d effect(s) to %s'):format(#parsed.effects, parsed.target), 'Comment' } },
      false,
      {}
    )
  end
end

vim.api.nvim_create_user_command('Iris', function(opts)
  local iris = require('iris')
  local cmd = opts.fargs[1]

  if cmd == 'tune' then
    require('iris.tune').run(opts.fargs[2])
  elseif cmd == 'reset' then
    vim.api.nvim_echo({ { ('Iris: dropped %d applied binding(s)'):format(iris.reset()), 'Comment' } }, false, {})
  elseif cmd == 'inspect' then
    vim.print(iris.inspect())
  elseif cmd == 'apply' then
    -- `:Iris apply window ...` still works; apply is just an optional word.
    apply(opts.args:gsub('^%s*apply%s+', ''))
  elseif cmd ~= nil and iris[cmd] ~= nil and type(iris[cmd]) == 'function' and #opts.fargs == 1 then
    iris[cmd]()
  else
    -- Anything else is read as `<target> <effect>(...), <effect>(...)`, which
    -- is the shortest thing to type and mirrors how a binding is written.
    apply(opts.args)
  end
end, {
  nargs = '+',
  desc = 'iris: :Iris <target> <effect>(args), ... or a subcommand',
  complete = function(_, line)
    local args = vim.split(vim.trim(line), '%s+')
    local function starting_with(candidates)
      return vim.tbl_filter(function(c)
        return vim.startswith(c, args[#args] or '')
      end, candidates)
    end

    if #args == 2 then
      return starting_with(vim.list_extend(vim.list_slice(require('iris.adapters').kinds(), 1), subcommands))
    end
    if args[2] == 'tune' and #args == 3 then
      return starting_with(require('iris.fx').names())
    end
    if args[2] == 'apply' and #args == 3 then
      return starting_with(require('iris.adapters').kinds())
    end
    return starting_with(require('iris.fx').names())
  end,
})
