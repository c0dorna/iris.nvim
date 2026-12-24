local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')
local config = require('iris.config')
local fx = require('iris.fx')

---First binding whose effects include `name`, plus the effect's index in it.
---@param bindings IrisBinding[]
---@param name string
---@return IrisBinding|nil binding
---@return number|nil index
function M.locate(bindings, name)
  for _, binding in ipairs(bindings or {}) do
    for i, effect in ipairs(binding.effects or {}) do
      if effect.name == name then
        return binding, i
      end
    end
  end
  return nil
end

---Pure key interpreter for the tuning loop, so the interactive part stays a
---thin shell around testable logic.
---@param value number
---@param meta IrisEffectMeta
---@param key string As returned by getcharstr, compared against vim.keycode
---@return number|'accept'|'cancel'
function M.adjust(value, meta, key)
  if key == vim.keycode('<CR>') then
    return 'accept'
  end
  if key == vim.keycode('<Esc>') or key == 'q' then
    return 'cancel'
  end
  if key == vim.keycode('<Right>') or key == vim.keycode('<Up>') then
    return math.min(meta.max, value + meta.step)
  end
  if key == vim.keycode('<Left>') or key == vim.keycode('<Down>') then
    return math.max(meta.min, value - meta.step)
  end
  return value
end

---Interactive loop: arrows adjust the parameter live on real windows, Enter
---prints the pasteable config line, Esc or q restores the original value.
---@param name string|nil Effect name, e.g. 'brightness'
function M.run(name)
  local constructor = name and fx.get(name)
  if constructor == nil then
    return error_module.throw(error_module.new(const.code.INVALID_EFFECT, 'tune: unknown effect: ' .. tostring(name)))
  end

  local binding, index = M.locate(config.options.bindings, name)
  if binding == nil then
    return error_module.throw(
      error_module.new(const.code.INVALID_EFFECT, 'tune: no active binding uses `' .. name .. '`')
    )
  end

  local api = require('iris.api')
  local param = next(binding.effects[index].params)
  local original = binding.effects[index].params[param]
  local meta = binding.effects[index].meta[param]
  local value = original

  while true do
    vim.cmd.redraw()
    vim.api.nvim_echo({
      { ('Iris tune %s: %s = %.2f  '):format(name, param, value), 'Title' },
      { '(arrows adjust, Enter accepts, Esc cancels)', 'Comment' },
    }, false, {})

    local key_ok, key = pcall(vim.fn.getcharstr)
    local result = key_ok and M.adjust(value, meta, key) or 'cancel'

    if result == 'accept' then
      vim.api.nvim_echo({ { ('fx.%s(%.2f)'):format(name, value), 'Normal' } }, true, {})
      return
    elseif result == 'cancel' then
      binding.effects[index] = constructor(original)
      api.refresh()
      vim.api.nvim_echo({ { 'Iris tune: cancelled', 'Comment' } }, false, {})
      return
    elseif result ~= value then
      value = result
      binding.effects[index] = constructor(value)
      api.refresh()
    end
  end
end

return M
