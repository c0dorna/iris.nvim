local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local const = require('iris.const.error')

---Warm/cool shift. 0 is identity, positive warms, negative cools.
---@param shift number -1 .. 1
---@return IrisEffect
function M.new(shift)
  if type(shift) ~= 'number' or shift < -1 or shift > 1 then
    error(
      error_module.new(
        const.code.INVALID_EFFECT,
        'temperature: shift must be a number in -1..1, got ' .. vim.inspect(shift)
      )
    )
  end
  return {
    kind = 'recolor',
    name = 'temperature',
    params = { shift = shift },
    meta = { shift = { min = -1, max = 1, step = 0.05 } },
    fn = function(sample)
      return color.temperature(sample.color, shift)
    end,
  }
end

return M
