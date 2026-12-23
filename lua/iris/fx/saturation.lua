local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local const = require('iris.const.error')

---Multiplicative saturation: pulls channels toward the luma grey.
---1 is identity, 0 is greyscale.
---@param factor number 0 .. 2
---@return IrisEffect
function M.new(factor)
  if type(factor) ~= 'number' or factor < 0 then
    error(
      error_module.new(
        const.code.INVALID_EFFECT,
        'saturation: factor must be a number >= 0, got ' .. vim.inspect(factor)
      )
    )
  end
  return {
    kind = 'recolor',
    name = 'saturation',
    params = { factor = factor },
    meta = { factor = { min = 0, max = 2, step = 0.05 } },
    fn = function(sample)
      return color.saturate(sample.color, factor)
    end,
  }
end

return M
