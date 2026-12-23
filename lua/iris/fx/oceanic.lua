local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local noise = require('iris.noise')
local spatial = require('iris.fx.spatial')

---Travelling wavefronts, displaced by fractal noise so they bend and break up
---instead of marching as clean stripes.
---
---`frequency` is crests per 100 columns, so the swell keeps its size whatever
---shape the window is: a pane that is thin on one axis no longer squashes the
---wave. The field scrolls continuously rather than looping, so there is no
---seam. In the troughs it contributes nothing and says so, which is what keeps
---it from laying near-black over the calm parts.
---`transparent = false` confines it to cells that have a colour of their own.
---@param opts? { speed?: number, frequency?: number, intensity?: number, blend?: string,
---alpha?: number, transparent?: boolean }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local common = spatial.common('oceanic', vim.tbl_extend('keep', opts, { speed = 0.12 }))
  local frequency, intensity = opts.frequency or 2.5, opts.intensity or 0.3
  spatial.range('oceanic', 'frequency', frequency, 0.1, 40)
  spatial.range('oceanic', 'intensity', intensity, 0, 1)

  return {
    kind = 'field',
    name = 'oceanic',
    animated = common.speed > 0,
    blend = common.blend,
    alpha = common.alpha,
    params = { speed = common.speed, frequency = frequency, intensity = intensity, transparent = common.transparent },
    meta = {
      speed = { min = 0, max = 4, step = 0.01 },
      frequency = { min = 0.1, max = 40, step = 0.1 },
      intensity = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      if spatial.skip(sample, common.transparent) then
        return nil
      end

      local x, y = spatial.coords(sample, 1)
      local drift = ctx.time / 1000 * common.speed

      -- Noise displaces the wave's phase, so crests wander and interfere
      -- rather than staying parallel. A plain sine here looked like a barcode.
      local swell = noise.fbm(x * 2.0 + drift * 0.5, y * 1.4 - drift * 0.3, 3)
      local wave = math.sin((x * frequency + y * frequency * 0.35 + swell * 2.2 - drift) * 2 * math.pi)
      local v = (wave + 1) / 2
      -- Biased toward the troughs so the surface reads as water with
      -- highlights on the crests, rather than an even wash.
      v = v * v * (0.35 + 0.65 * swell)

      local tone = color.hsl_to_rgb({ h = 186 + 46 * v, s = 0.55 + 0.2 * v, l = 0.26 + 0.42 * v })
      return spatial.lay(sample, tone, v * math.min(1, intensity * 2.4))
    end,
  }
end

return M
