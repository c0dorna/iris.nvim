if vim.g.loaded_iris then
  return
end
vim.g.loaded_iris = true

local subcommands = { 'enable', 'disable', 'toggle', 'refresh', 'inspect', 'tune', 'apply', 'reset' }

---Parses `name` or `name=value` into an effect, so a whole binding fits on one
---command line: `:Iris apply window brightness=0.4 saturation=0.3`.
---@param token string
---@return IrisEffect|nil effect
---@return string|nil err
local function parse_effect(token)
  local name, value = token:match('^([%a_]+)=(.+)$')
  name = name or token
  if value ~= nil and tonumber(value) == nil then
    return nil, 'Iris: `' .. token .. '` has a non-numeric value'
  end
  local built = require('iris.fx').build(name, value and tonumber(value) or nil)
  if built == nil then
    return nil, 'Iris: unknown effect `' .. name .. '`'
  end
  return built, nil
end

---@param fargs string[]
local function apply(fargs)
  local target = fargs[2]
  if target == nil or fargs[3] == nil then
    return vim.api.nvim_err_writeln('Iris: usage is :Iris apply <target> <effect>[=value] ...')
  end

  local effects = {}
  for i = 3, #fargs do
    local effect, err = parse_effect(fargs[i])
    if effect == nil then
      return vim.api.nvim_err_writeln(err)
    end
    effects[#effects + 1] = effect
  end

  if require('iris').apply({ target = target, effects = effects }) ~= nil then
    vim.api.nvim_echo({ { ('Iris: applied %d effect(s) to %s'):format(#effects, target), 'Comment' } }, false, {})
  end
end

vim.api.nvim_create_user_command('Iris', function(opts)
  local iris = require('iris')
  local cmd = opts.fargs[1]
  if cmd == 'tune' then
    require('iris.tune').run(opts.fargs[2])
  elseif cmd == 'apply' then
    apply(opts.fargs)
  elseif cmd == 'reset' then
    vim.api.nvim_echo({ { ('Iris: dropped %d applied binding(s)'):format(iris.reset()), 'Comment' } }, false, {})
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
    local function starting_with(candidates)
      return vim.tbl_filter(function(c)
        return vim.startswith(c, args[#args] or '')
      end, candidates)
    end

    if #args == 2 then
      return starting_with(subcommands)
    end
    if args[2] == 'tune' and #args == 3 then
      return starting_with(require('iris.fx').names())
    end
    if args[2] == 'apply' then
      -- Position 3 is the target; everything after it is an effect.
      return starting_with(#args == 3 and require('iris.adapters').kinds() or require('iris.fx').names())
    end
    return {}
  end,
})
