local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local spatial = require('iris.fx.spatial')

---Deterministic 0..1 hash of a cell. Sine-based rather than integer-mixed:
---Lua numbers are doubles, and the usual big-prime integer mixes overflow 2^53
---and stop being deterministic across platforms.
---@param row number
---@param col number
---@param salt number
---@return number
local function hash01(row, col, salt)
  local s = math.sin(row * 12.9898 + col * 78.233 + salt * 37.719) * 43758.5453
  return s - math.floor(s)
end

---A starfield that lives and dies. A cell is drawn, fades up to its own
---colour, fades back down, and goes out; some other cell is drawn next. Every
---cell is a candidate every cycle, so nothing is permanently a star and
---nothing is permanently empty, and `density` says how many burn at once.
---
---Each cell keeps its own offset into the cycle, so births are spread through
---time instead of the whole field pulsing together.
---
---Returns nil almost everywhere, which an adapter honours by leaving those
---cells untouched. At the ends of a life the star is indistinguishable from
---what was under it, so it returns nil there too rather than painting the
---surface back over a glyph.
---`transparent = false` keeps stars off cells the terminal shows through.
---@param opts? { speed?: number, density?: number, hue?: number, blend?: string,
---alpha?: number, transparent?: boolean }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local common = spatial.common('galaxy', vim.tbl_extend('keep', opts, { speed = 0.25 }))
  local density, hue = opts.density or 0.04, opts.hue or 210
  spatial.range('galaxy', 'density', density, 0, 1)
  spatial.range('galaxy', 'hue', hue, -360, 720)

  return {
    kind = 'point',
    name = 'galaxy',
    animated = common.speed > 0,
    blend = common.blend,
    alpha = common.alpha,
    params = { speed = common.speed, density = density, hue = hue, transparent = common.transparent },
    meta = {
      speed = { min = 0, max = 4, step = 0.05 },
      density = { min = 0, max = 1, step = 0.01 },
      hue = { min = 0, max = 360, step = 5 },
    },
    fn = function(sample, ctx)
      if spatial.skip(sample, common.transparent) then
        return nil
      end

      local offset = hash01(sample.row, sample.col, 3)
      local phase = ctx.time / 1000 * common.speed + offset
      local cycle = math.floor(phase)
      -- The draw is made again every cycle, so a cell that held a star gives
      -- it up and another takes its place.
      if hash01(sample.row, sample.col, cycle * 2 + 7) > density then
        return nil
      end

      local life = math.sin(math.pi * (phase - cycle))
      local star = color.hsl_to_rgb({ h = hue + 40 * offset, s = 0.25, l = 0.88 })
      return spatial.lay(sample, star, life)
    end,
  }
end

return M
