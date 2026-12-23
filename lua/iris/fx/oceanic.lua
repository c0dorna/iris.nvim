local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local const = require('iris.const.error')

local VALID_BLEND = { over = true, multiply = true, screen = true, add = true }

---A travelling wave across the whole surface. Dense by construction, like any
---field: every cell gets an answer.
---Positions are normalized to 0..1 so the effect reads the same at any size.
---@param opts? { period?: number, frequency?: number, intensity?: number, blend?: string, alpha?: number }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local period, frequency = opts.period or 9000, opts.frequency or 1.5
  local intensity, blend, alpha = opts.intensity or 0.3, opts.blend or 'over', opts.alpha == nil and 1 or opts.alpha

  if type(period) ~= 'number' or period <= 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'oceanic: period must be a positive number of milliseconds'))
  end
  if type(frequency) ~= 'number' or frequency <= 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'oceanic: frequency must be a positive number'))
  end
  if type(intensity) ~= 'number' or intensity < 0 or intensity > 1 then
    error(error_module.new(const.code.INVALID_EFFECT, 'oceanic: intensity must be a number in 0..1'))
  end
  if not VALID_BLEND[blend] then
    error(error_module.new(const.code.INVALID_EFFECT, 'oceanic: blend must be over, multiply, screen or add'))
  end

  return {
    kind = 'field',
    name = 'oceanic',
    animated = true,
    blend = blend,
    alpha = alpha,
    params = { period = period, frequency = frequency, intensity = intensity },
    meta = {
      period = { min = 1000, max = 60000, step = 500 },
      frequency = { min = 0.2, max = 6, step = 0.1 },
      intensity = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      local x = (sample.col - 1) / math.max(1, sample.width - 1)
      local y = (sample.row - 1) / math.max(1, sample.height - 1)
      local t = 2 * math.pi * ((ctx.time % period) / period)
      -- Summed, not multiplied. Multiplying two counter-travelling waves makes
      -- both flip sign together at half a period, so the product returns to
      -- itself and the surface visibly freezes twice per cycle. Summing keeps
      -- the exact loop at a full period without that degeneracy.
      local wave = math.sin(2 * math.pi * frequency * x + t) + math.sin(2 * math.pi * frequency * 0.6 * y - t)
      local v = (wave / 2 + 1) / 2
      return color.hsl_to_rgb({ h = 188 + 42 * v, s = 0.62, l = intensity * (0.35 + 0.65 * v) })
    end,
  }
end

return M
