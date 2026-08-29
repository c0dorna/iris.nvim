local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local const = require('iris.const.error')
local noise = require('iris.noise')

local VALID_BLEND = { over = true, multiply = true, screen = true, add = true }

---A drifting field of warm plasma: fractal noise pushed through a heat ramp,
---with the layers moving at different rates so the surface churns instead of
---sliding rigidly. Dense by construction, like any field.
---Positions normalize to 0..1, and the field scrolls rather than looping.
---@param opts? { speed?: number, scale?: number, intensity?: number, blend?: string, alpha?: number }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local speed, scale = opts.speed or 0.08, opts.scale or 2.2
  local intensity, blend, alpha = opts.intensity or 0.35, opts.blend or 'over', opts.alpha == nil and 1 or opts.alpha

  if type(speed) ~= 'number' or speed < 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'solar: speed must be a number >= 0'))
  end
  if type(scale) ~= 'number' or scale <= 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'solar: scale must be a positive number'))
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
    animated = speed > 0,
    blend = blend,
    alpha = alpha,
    params = { speed = speed, scale = scale, intensity = intensity },
    meta = {
      speed = { min = 0, max = 4, step = 0.01 },
      scale = { min = 0.5, max = 10, step = 0.1 },
      intensity = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      local x = (sample.col - 1) / math.max(1, sample.width - 1)
      local y = (sample.row - 1) / math.max(1, sample.height - 1)
      local drift = ctx.time / 1000 * speed

      -- Two fields at different rates and directions. One alone slides as a
      -- rigid sheet; the difference between them churns.
      local a = noise.fbm(x * scale + drift, y * scale * 0.8 - drift * 0.6, 4)
      local b = noise.fbm(x * scale * 1.7 - drift * 0.4, y * scale * 1.3 + drift * 0.9, 3)
      local heat = math.max(0, math.min(1, a * 0.65 + b * 0.55 - 0.15))
      -- Cubed so most of the pane sits dark and the hot filaments stay narrow.
      heat = heat * heat * heat

      return color.hsl_to_rgb({ h = 6 + 52 * heat, s = 0.88 - 0.25 * heat, l = intensity * heat })
    end,
  }
end

return M
