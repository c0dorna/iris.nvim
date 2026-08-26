local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local const = require('iris.const.error')

local VALID_BLEND = { over = true, multiply = true, screen = true, add = true }

---A warm light source drifting through the window. Dense by construction: a
---field always answers, even far from the centre, where it answers with the
---near-black tail of the ramp.
---Positions are normalized to 0..1 so the effect reads the same at any size.
---@param opts? { period?: number, radius?: number, intensity?: number, blend?: string, alpha?: number }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local period, radius = opts.period or 12000, opts.radius or 0.6
  local intensity, blend, alpha = opts.intensity or 0.35, opts.blend or 'over', opts.alpha == nil and 1 or opts.alpha

  if type(period) ~= 'number' or period <= 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'solar: period must be a positive number of milliseconds'))
  end
  if type(radius) ~= 'number' or radius <= 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'solar: radius must be a positive number'))
  end
  if type(intensity) ~= 'number' or intensity < 0 or intensity > 1 then
    error(error_module.new(const.code.INVALID_EFFECT, 'solar: intensity must be a number in 0..1'))
  end
  if not VALID_BLEND[blend] then
    error(error_module.new(const.code.INVALID_EFFECT, 'solar: blend must be over, multiply, screen or add'))
  end

  return {
    kind = 'field',
    name = 'solar',
    animated = true,
    blend = blend,
    alpha = alpha,
    params = { period = period, radius = radius, intensity = intensity },
    meta = {
      period = { min = 1000, max = 60000, step = 500 },
      radius = { min = 0.1, max = 2, step = 0.05 },
      intensity = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      local x = (sample.col - 1) / math.max(1, sample.width - 1)
      local y = (sample.row - 1) / math.max(1, sample.height - 1)
      local t = 2 * math.pi * ((ctx.time % period) / period)
      local dx, dy = x - (0.5 + 0.3 * math.cos(t)), y - (0.5 + 0.3 * math.sin(t))
      local heat = math.max(0, 1 - math.sqrt(dx * dx + dy * dy) / radius)
      -- Hue walks red to gold as heat rises, so the core reads hotter than the
      -- rim rather than just brighter.
      return color.hsl_to_rgb({ h = 8 + 46 * heat, s = 0.85, l = intensity * heat * heat })
    end,
  }
end

return M
