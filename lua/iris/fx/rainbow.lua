local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local const = require('iris.const.error')

---Animated hue rotation. Keeps the sample's own saturation and lightness, so
---it works under any colorscheme: a dark comment stays dark and only the hue
---travels. Greys have no hue and come out unchanged.
---Time is injected through `ctx`, never read from a clock here.
---@param opts? { period?: number, strength?: number }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local period = opts.period or 2000
  local strength = opts.strength or 1
  if type(period) ~= 'number' or period <= 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'rainbow: period must be a positive number of milliseconds'))
  end
  if type(strength) ~= 'number' or strength < 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'rainbow: strength must be a number >= 0'))
  end
  return {
    kind = 'recolor',
    name = 'rainbow',
    animated = true,
    params = { period = period, strength = strength },
    meta = {
      period = { min = 200, max = 10000, step = 100 },
      strength = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      local hsl = color.rgb_to_hsl(sample.color)
      hsl.h = hsl.h + strength * 360 * ((ctx.time % period) / period)
      return color.hsl_to_rgb(hsl)
    end,
  }
end

return M
