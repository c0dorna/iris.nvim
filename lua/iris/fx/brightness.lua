local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local const = require('iris.const.error')

---Multiplicative brightness. 1 is identity, 0.5 halves every channel.
---@param factor number 0 .. 2
---@return IrisEffect
function M.new(factor)
  if type(factor) ~= 'number' or factor < 0 then
    error(
      error_module.new(
        const.code.INVALID_EFFECT,
        'brightness: factor must be a number >= 0, got ' .. vim.inspect(factor)
      )
    )
  end
  return {
    kind = 'recolor',
    name = 'brightness',
    params = { factor = factor },
    meta = { factor = { min = 0, max = 2, step = 0.05 } },
    fn = function(sample)
      return color.scale(sample.color, factor)
    end,
  }
end

return M
