local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local const = require('iris.const.error')

local VALID_BLEND = { over = true, multiply = true, screen = true, add = true }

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

---A sparse starfield. Placement is a pure hash of the cell, so stars hold
---still and only their brightness breathes; a starfield that re-rolls every
---frame reads as noise. Returns nil almost everywhere, which the adapter must
---honour by leaving those cells untouched.
---@param opts? { period?: number, density?: number, hue?: number, blend?: string, alpha?: number }
---@return IrisEffect
function M.new(opts)
  opts = opts or {}
  local period, density = opts.period or 4000, opts.density or 0.04
  local hue, blend, alpha = opts.hue or 210, opts.blend or 'over', opts.alpha == nil and 1 or opts.alpha

  if type(period) ~= 'number' or period <= 0 then
    error(error_module.new(const.code.INVALID_EFFECT, 'galaxy: period must be a positive number of milliseconds'))
  end
  if type(density) ~= 'number' or density < 0 or density > 1 then
    error(error_module.new(const.code.INVALID_EFFECT, 'galaxy: density must be a number in 0..1'))
  end
  if not VALID_BLEND[blend] then
    error(error_module.new(const.code.INVALID_EFFECT, 'galaxy: blend must be over, multiply, screen or add'))
  end

  return {
    kind = 'point',
    name = 'galaxy',
    animated = true,
    blend = blend,
    alpha = alpha,
    params = { period = period, density = density, hue = hue },
    meta = {
      period = { min = 500, max = 20000, step = 250 },
      density = { min = 0, max = 1, step = 0.01 },
      hue = { min = 0, max = 360, step = 5 },
    },
    fn = function(sample, ctx)
      local seed = hash01(sample.row, sample.col, 1)
      if seed > density then
        return nil
      end
      -- Each star gets its own phase offset, so the field shimmers instead of
      -- pulsing in unison.
      local offset = hash01(sample.row, sample.col, 2)
      local twinkle = 0.5 + 0.5 * math.sin(2 * math.pi * ((ctx.time % period) / period + offset))
      return color.hsl_to_rgb({ h = hue + 40 * offset, s = 0.25, l = 0.55 + 0.4 * twinkle })
    end,
  }
end

return M
