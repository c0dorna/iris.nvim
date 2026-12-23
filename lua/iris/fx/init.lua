local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')

---Constructor registry. Keyed by effect name so `:Iris tune <name>` can
---rebuild a spec from an adjusted parameter.
local constructors = {
  brightness = require('iris.fx.brightness').new,
  saturation = require('iris.fx.saturation').new,
  temperature = require('iris.fx.temperature').new,
  rainbow = require('iris.fx.rainbow').new,
  solar = require('iris.fx.solar').new,
  oceanic = require('iris.fx.oceanic').new,
  galaxy = require('iris.fx.galaxy').new,
  hue = require('iris.fx.hue').new,
  toward = require('iris.fx.toward').new,
}

M.brightness = constructors.brightness
M.saturation = constructors.saturation
M.temperature = constructors.temperature
M.rainbow = constructors.rainbow
M.solar = constructors.solar
M.oceanic = constructors.oceanic
M.galaxy = constructors.galaxy
M.hue = constructors.hue
M.toward = constructors.toward

---@param name string
---@return (fun(param: number): IrisEffect)|nil
function M.get(name)
  return constructors[name]
end

---How to build each effect from a single number, for `:Iris apply` and any
---other caller that has a name and at most one value. Scalar effects take the
---number directly; the rest take it under their most interesting key. The
---defaults are what a bare `:Iris apply <target> <effect>` produces, chosen to
---be visible rather than subtle.
---@type table<string, { scalar?: boolean, key?: string, default: number }>
local PRIMARY = {
  brightness = { scalar = true, default = 0.5 },
  saturation = { scalar = true, default = 0.5 },
  temperature = { scalar = true, default = 0.3 },
  hue = { scalar = true, default = 60 },
  rainbow = { key = 'speed', default = 0.3 },
  solar = { key = 'speed', default = 0.08 },
  oceanic = { key = 'speed', default = 0.12 },
  galaxy = { key = 'density', default = 0.05 },
}

---Every registered effect name, sorted, for command completion.
---@return string[]
function M.names()
  local out = vim.tbl_keys(constructors)
  table.sort(out)
  return out
end

---Builds an effect from a name and at most one number, bridging the two
---constructor shapes so a caller with a string does not need to know which.
---@param name string
---@param value? number
---@return IrisEffect|nil
function M.build(name, value)
  local ctor, spec = constructors[name], PRIMARY[name]
  if ctor == nil or spec == nil then
    return nil
  end
  local resolved = value == nil and spec.default or value
  return spec.scalar and ctor(resolved) or ctor({ [spec.key] = resolved })
end

---Wraps a user-supplied spec, validating the shared shape. Custom effects get
---no privileged path: the returned table is the same shape as a built-in.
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
  -- custom field or point effect could not say how it composites, which every
  -- built-in one can.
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
