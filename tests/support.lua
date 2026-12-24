---Fixtures the specs share.
---
---iris ships no premade effects any more, so a spec that needs "something that
---paints a background" or "something that recolors" builds it here rather than
---reaching for a catalogue that no longer exists. Keeping them in one place
---also means a spec reads as what it is testing (an adapter, a region, a
---scope) rather than as a wiring.
local M = {}

local n = require('iris.node')

---A flat field that covers everything, in one colour. The simplest thing that
---makes an adapter paint a background.
---@param color? string
---@param coverage? number
---@return IrisNode
function M.wash(color, coverage)
  return n.colorize({ of = coverage or 1, color = color or '#3366cc' })
end

---A field that varies across the pane, for the specs that need neighbouring
---cells to differ.
---@param color? string
---@return IrisNode
function M.ramp(color)
  return n.colorize({ of = n.gradient({ axis = 'x' }), color = color or '#3366cc' })
end

---Sparse lit cells, for the specs about point behaviour. Deterministic: a
---threshold over a gradient lights a known edge rather than a random scatter.
---@param color? string
---@return IrisNode
function M.speckle(color)
  return n.colorize({
    of = n.shape({ at = n.threshold({ of = n.gradient({ axis = 'x' }), above = 0.88 }), radius = 0 }),
    color = color or '#ffeeaa',
  })
end

---A recolor chain: multiplicative, so it never collapses a dark colour.
---@param factor? number
---@return IrisNode
function M.dim(factor)
  return n.brightness({ factor = factor or 0.5 })
end

---A recolor that always produces a different colour from what it was given,
---for the specs that need the chain to have said something.
---@param color? string
---@return IrisNode
function M.tint(color)
  return n.toward({ to = color or '#22cc55', amount = 1 })
end

---A binding carrying one wiring.
---@param wiring IrisNode
---@param opts? table
---@return table
function M.binding(wiring, opts)
  local out = { when = 'always', target = (opts or {}).target or 'window', graph = wiring }
  for key, value in pairs(opts or {}) do
    out[key] = value
  end
  return out
end

---A recolor effect object: multiplicative, like the dimming iris was built
---for. Supplied through `fx.custom`, which is the contract an outside plugin
---uses, so the specs that exercise the effect path keep exercising the real
---thing rather than something privileged.
---@param factor? number
---@return IrisEffect
function M.scale(factor)
  factor = factor or 0.5
  return M.effect('recolor', function(sample)
    return require('iris.color').scale(sample.color, factor)
  end, { name = 'scale', params = { factor = factor } })
end

---A recolor effect that says it varies with the clock.
---@return IrisEffect
function M.animated()
  return M.effect('recolor', function(sample, ctx)
    return require('iris.color').scale(sample.color, 0.5 + 0.5 * math.abs(math.sin((ctx.time or 0) / 500)))
  end, { name = 'animated', animated = true })
end

---A recolor effect that answers with a definite colour whatever it was given,
---for the specs that need the chain to have said something even over a
---transparent surface, where scaling has nothing to work on.
---@param color? table
---@return IrisEffect
function M.flat_effect(color)
  color = color or { r = 90, g = 140, b = 110 }
  return M.effect('recolor', function()
    return color
  end, { name = 'flat' })
end

---A dense field effect: a colour everywhere, varying across the pane.
---@param extra? table
---@return IrisEffect
function M.field_effect(extra)
  return M.effect('field', function(sample)
    local t = ((sample.col or 1) % 16) / 16
    return { r = 40 + 200 * t, g = 60, b = 180 - 120 * t }
  end, vim.tbl_extend('force', { name = 'field' }, extra or {}))
end

---A sparse point effect: lights every fourth column and nothing else.
---@param extra? table
---@return IrisEffect
function M.point_effect(extra)
  return M.effect('point', function(sample)
    -- deliberately sparse: a point effect that lit a quarter of the pane
    -- would not be testing sparseness at all
    if (sample.col or 1) % 8 ~= 0 or (sample.row or 1) % 3 ~= 0 then
      return nil
    end
    return { r = 255, g = 220, b = 120 }
  end, vim.tbl_extend('force', { name = 'point' }, extra or {}))
end

---An effect object, the shape an outside plugin supplies through `fx.custom`.
---Kept because that contract is public and has to stay tested.
---@param kind 'recolor'|'field'|'point'
---@param fn function
---@param extra? table
---@return IrisEffect
function M.effect(kind, fn, extra)
  local spec = { kind = kind, name = 'spec_' .. kind, fn = fn }
  for key, value in pairs(extra or {}) do
    spec[key] = value
  end
  return require('iris.fx').custom(spec)
end

return M
