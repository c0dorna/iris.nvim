---The escape hatch, and nothing else.
---
---iris used to ship a catalogue of finished effects here. It does not any
---more: a look is a wiring of nodes (see `iris.node`), and the looks that used
---to live in this directory are in `iris.recipes`, rebuilt from those public
---nodes with nothing privileged about them.
---
---What survives is `custom`, because an outside plugin needs a way to supply
---its own function and get back the effect object iris composes. That object
---is a stable contract: `kind`, `name`, `animated`, `positional`, `blend`,
---`alpha`, `params`, `meta`, `fn`, where `fn(sample, ctx)` is handed a sample
---of `{ color, row, col, width, height, transparent, channel }` and a context
---carrying `time`. Effects supplied this way compose alongside wirings.
local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')

---No effects ship any more. Kept so callers that enumerate what is available
---keep working while they move to `iris.recipes.names`.
---@return string[]
function M.names()
  return {}
end

---@param _name string
---@return nil
function M.get(_name)
  return nil
end

---@param _name string
---@param _value? number
---@return nil
function M.build(_name, _value)
  return nil
end

---Wraps a caller-supplied spec, validating the shared shape.
---@param spec table
---@return IrisEffect
function M.custom(spec)
  if
    type(spec) ~= 'table'
    or type(spec.name) ~= 'string'
    or type(spec.fn) ~= 'function'
    or (spec.kind ~= 'recolor' and spec.kind ~= 'field' and spec.kind ~= 'point')
  then
    error(error_module.new(const.code.INVALID_EFFECT, 'custom: spec needs kind (recolor|field|point), name, fn'))
  end
  -- blend and alpha come through rather than being dropped: without them a
  -- custom field or point effect could not say how it composites.
  return {
    kind = spec.kind,
    name = spec.name,
    animated = spec.animated,
    -- A recolor effect that reads row or col has to say so: without it the
    -- engine runs the chain once for a whole pane, which is right for every
    -- position-blind one and wrong for this.
    positional = spec.positional,
    blend = spec.blend,
    alpha = spec.alpha,
    params = spec.params or {},
    meta = spec.meta,
    fn = spec.fn,
  }
end

return M
