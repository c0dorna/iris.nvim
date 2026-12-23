local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local const = require('iris.const.error')

M.VALID_BLEND = { over = true, multiply = true, screen = true, add = true }

---Coverage below this reads as nothing at all, so the cell is left as it was.
---This is what keeps a quiet field from laying a near-black wash over a
---transparent pane: where an effect has nothing to contribute it says so,
---rather than contributing black.
M.CUTOFF = 0.02

---Cells per pattern unit are measured against this width rather than the
---window's. A pattern sized to the pane squashes when the pane is thin and
---stretches when it is wide, which is wrong: the same effect should look the
---same whatever shape the window is.
M.REFERENCE = 100

---A terminal cell is about twice as tall as it is wide, so vertical distance
---counts double. Without this every pattern comes out stretched upward.
M.CELL_ASPECT = 2.0

---Pattern coordinates for a cell, in units where 1.0 is `scale` cells across.
---@param sample IrisSample
---@param scale number Cells per pattern unit, per `REFERENCE` columns
---@return number x
---@return number y
function M.coords(sample, scale)
  return ((sample.col or 1) - 1) / M.REFERENCE * scale, ((sample.row or 1) - 1) / M.REFERENCE * scale * M.CELL_ASPECT
end

---Whether this cell is off limits. `transparent = false` means the effect only
---touches cells that have a colour of their own, which is the one way to keep
---an effect off the parts of a pane the terminal shows through.
---@param sample IrisSample
---@param transparent boolean
---@return boolean
function M.skip(sample, transparent)
  return sample.transparent == true and not transparent
end

---Lays `tone` over whatever is under the cell by `coverage`. Nil below the
---cutoff, which an adapter honours by leaving the cell untouched.
---@param sample IrisSample
---@param tone IrisRgb
---@param coverage number 0..1
---@return IrisRgb|nil
function M.lay(sample, tone, coverage)
  if coverage < M.CUTOFF then
    return nil
  end
  return color.mix(sample.color or { r = 0, g = 0, b = 0 }, tone, math.min(1, coverage))
end

---Shared validation for the options every position-driven effect takes.
---@param name string
---@param opts table
---@return { speed: number, blend: string, alpha: number, transparent: boolean }
function M.common(name, opts)
  local speed = opts.speed == nil and 0 or opts.speed
  local blend = opts.blend or 'over'
  local alpha = opts.alpha == nil and 1 or opts.alpha
  local transparent = opts.transparent == nil and true or opts.transparent

  if type(speed) ~= 'number' or speed < 0 then
    error(error_module.new(const.code.INVALID_EFFECT, name .. ': speed must be a number >= 0 (cycles per second)'))
  end
  if not M.VALID_BLEND[blend] then
    error(error_module.new(const.code.INVALID_EFFECT, name .. ': blend must be over, multiply, screen or add'))
  end
  if type(alpha) ~= 'number' or alpha < 0 or alpha > 1 then
    error(error_module.new(const.code.INVALID_EFFECT, name .. ': alpha must be a number in 0..1'))
  end
  if type(transparent) ~= 'boolean' then
    error(error_module.new(const.code.INVALID_EFFECT, name .. ': transparent must be true or false'))
  end
  return { speed = speed, blend = blend, alpha = alpha, transparent = transparent }
end

---@param name string
---@param label string
---@param value any
---@param min number
---@param max number
function M.range(name, label, value, min, max)
  if type(value) ~= 'number' or value < min or value > max then
    error(
      error_module.new(const.code.INVALID_EFFECT, ('%s: %s must be a number in %g..%g'):format(name, label, min, max))
    )
  end
end

return M
