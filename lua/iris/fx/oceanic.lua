local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local const = require('iris.const.error')
local noise = require('iris.noise')

local VALID_BLEND = { over = true, multiply = true, screen = true, add = true }

---Travelling wavefronts, displaced by fractal noise so they bend and break up
---instead of marching as clean stripes. Dense by construction, like any field.
---Positions normalize to 0..1 so it reads the same at any window size, and the
---field scrolls continuously rather than looping, so there is no seam.
---@param opts? { speed?: number, frequency?: number, intensity?: number, blend?: string, alpha?: number }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local speed, frequency = opts.speed or 0.12, opts.frequency or 2.5
  local intensity, blend, alpha = opts.intensity or 0.3, opts.blend or 'over', opts.alpha == nil and 1 or opts.alpha

  if type(speed) ~= 'number' or speed < 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'oceanic: speed must be a number >= 0'))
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
    animated = speed > 0,
    blend = blend,
    alpha = alpha,
    params = { speed = speed, frequency = frequency, intensity = intensity },
    meta = {
      speed = { min = 0, max = 4, step = 0.01 },
      frequency = { min = 0.2, max = 8, step = 0.1 },
      intensity = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      local x = (sample.col - 1) / math.max(1, sample.width - 1)
      local y = (sample.row - 1) / math.max(1, sample.height - 1)
      local drift = ctx.time / 1000 * speed

      -- Noise displaces the wave's phase, so crests wander and interfere
      -- rather than staying parallel. A plain sine here looked like a barcode.
      local swell = noise.fbm(x * 2.0 + drift * 0.5, y * 1.4 - drift * 0.3, 3)
      local wave = math.sin((x * frequency + y * frequency * 0.35 + swell * 2.2 - drift) * 2 * math.pi)
      local v = (wave + 1) / 2
      -- Bias toward the troughs so the surface reads as water with highlights
      -- on the crests, rather than an even wash.
      v = v * v * (0.35 + 0.65 * swell)

      return color.hsl_to_rgb({ h = 186 + 46 * v, s = 0.55 + 0.2 * v, l = intensity * (0.18 + 0.82 * v) })
    end,
  }
end

return M
