local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local noise = require('iris.noise')
local spatial = require('iris.fx.spatial')

---A drifting field of warm plasma: fractal noise pushed through a heat ramp,
---with the layers moving at different rates so the surface churns instead of
---sliding rigidly.
---
---`scale` is pattern units per 100 columns, so the filaments keep their size
---whatever shape the window is. Where the field is cool it contributes nothing
---and says so, which is what keeps it off the quiet parts of a pane instead of
---washing them with near-black.
---`transparent = false` confines it to cells that have a colour of their own.
---@param opts? { speed?: number, scale?: number, intensity?: number, blend?: string,
---alpha?: number, transparent?: boolean }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local common = spatial.common('solar', vim.tbl_extend('keep', opts, { speed = 0.08 }))
  local scale, intensity = opts.scale or 2.2, opts.intensity or 0.35
  spatial.range('solar', 'scale', scale, 0.1, 40)
  spatial.range('solar', 'intensity', intensity, 0, 1)

  return {
    kind = 'field',
    name = 'solar',
    animated = common.speed > 0,
    blend = common.blend,
    alpha = common.alpha,
    params = { speed = common.speed, scale = scale, intensity = intensity, transparent = common.transparent },
    meta = {
      speed = { min = 0, max = 4, step = 0.01 },
      scale = { min = 0.1, max = 40, step = 0.1 },
      intensity = { min = 0, max = 1, step = 0.05 },
    },
    fn = function(sample, ctx)
      if spatial.skip(sample, common.transparent) then
        return nil
      end

      local x, y = spatial.coords(sample, scale)
      local drift = ctx.time / 1000 * common.speed

      -- Two fields at different rates and directions. One alone slides as a
      -- rigid sheet; the difference between them churns.
      local a = noise.fbm(x + drift, y * 0.8 - drift * 0.6, 4)
      local b = noise.fbm(x * 1.7 - drift * 0.4, y * 1.3 + drift * 0.9, 3)
      local heat = math.max(0, math.min(1, a * 0.65 + b * 0.55 - 0.15))
      -- Cubed so most of the pane sits quiet and the hot filaments stay narrow.
      heat = heat * heat * heat

      local tone = color.hsl_to_rgb({ h = 6 + 52 * heat, s = 0.88 - 0.25 * heat, l = 0.22 + 0.5 * heat })
      return spatial.lay(sample, tone, heat * math.min(1, intensity * 2.4))
    end,
  }
end

return M
