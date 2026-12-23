if vim.g.loaded_iris then
  return
end
vim.g.loaded_iris = true

local subcommands = { 'enable', 'disable', 'toggle', 'refresh', 'inspect', 'tune' }

vim.api.nvim_create_user_command('Iris', function(opts)
  local iris = require('iris')
  local cmd = opts.fargs[1]
  if cmd == 'tune' then
    require('iris.tune').run(opts.fargs[2])
  elseif cmd == 'inspect' then
    vim.print(iris.inspect())
  elseif iris[cmd] ~= nil then
    iris[cmd]()
  else
    vim.api.nvim_err_writeln('Iris: unknown subcommand: ' .. tostring(cmd))
  end
end, {
  nargs = '+',
  complete = function(_, line)
    local args = vim.split(vim.trim(line), '%s+')
    if #args == 2 then
      return vim.tbl_filter(function(c)
        return vim.startswith(c, args[2] or '')
      end, subcommands)
    end
    if #args == 3 and args[2] == 'tune' then
      return { 'brightness', 'saturation', 'temperature' }
    end
    return {}
  end,
})
