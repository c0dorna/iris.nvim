local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local const = require('iris.const.error')

---Rotates hue by a fixed number of degrees, positive or negative, leaving
---saturation and lightness alone. A grey has no hue and comes out unchanged.
---@param shift number Degrees, may be negative and may exceed 360
---@return IrisEffect
function M.new(shift)
  if type(shift) ~= 'number' then
    error(error_module.new(const.code.INVALID_EFFECT, 'hue: shift must be a number of degrees'))
  end
  return {
    kind = 'recolor',
    name = 'hue',
    params = { shift = shift },
    meta = { shift = { min = -180, max = 180, step = 5 } },
    fn = function(sample)
      local hsl = color.rgb_to_hsl(sample.color)
      hsl.h = hsl.h + shift
      return color.hsl_to_rgb(hsl)
    end,
  }
end

return M
