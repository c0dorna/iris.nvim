local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local const = require('iris.const.error')

---Animated hue rotation. Keeps the sample's own saturation and lightness, so
---it works under any colorscheme: a dark comment stays dark and only the hue
---travels. Greys have no hue and come out unchanged.
---Time is injected through `ctx`, never read from a clock here.
---`strength` is how much of the wheel one cycle covers: 1 travels the whole
---wheel each second at `speed = 1`, and 0.5 takes two cycles to come back
---around. Every value rotates continuously; none of them snaps.
---@param opts? { speed?: number, strength?: number, min_saturation?: number }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local speed = opts.speed or 0.3
  local strength = opts.strength or 1
  local min_saturation = opts.min_saturation or 0
  if type(speed) ~= 'number' or speed < 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'rainbow: speed must be a number >= 0 (cycles per second)'))
  end
  if type(strength) ~= 'number' or strength < 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'rainbow: strength must be a number >= 0'))
  end
  if type(min_saturation) ~= 'number' or min_saturation < 0 or min_saturation > 1 then
    error(error_module.new(const.code.INVALID_EFFECT, 'rainbow: min_saturation must be a number in 0..1'))
  end
  return {
    kind = 'recolor',
    name = 'rainbow',
    animated = speed > 0,
    params = { speed = speed, strength = strength, min_saturation = min_saturation },
    meta = {
      speed = { min = 0, max = 8, step = 0.05 },
      strength = { min = 0, max = 1, step = 0.05 },
      min_saturation = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      local hsl = color.rgb_to_hsl(sample.color)
      -- A grey has no hue to travel, which is correct for body text but means
      -- a white cursor or a monochrome theme sits perfectly still. Raising the
      -- floor gives those something to rotate. Lightness has to come with it:
      -- chroma is zero at pure white and pure black whatever the saturation,
      -- so a white cursor stays white until it is pulled off the extreme.
      if hsl.s < min_saturation then
        hsl.s = min_saturation
        hsl.l = math.max(0.25, math.min(0.75, hsl.l))
      end
      -- The rotation is unbounded and wraps in the conversion, so it is
      -- continuous for every strength. Sweeping a fraction of the wheel and
      -- starting over, which is what this used to do, snapped back by that
      -- fraction once a cycle for any strength below 1.
      hsl.h = hsl.h + strength * 360 * (ctx.time / 1000 * speed)
      return color.hsl_to_rgb(hsl)
    end,
  }
end

return M
