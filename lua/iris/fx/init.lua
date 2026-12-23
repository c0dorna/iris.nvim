local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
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
}

M.brightness = constructors.brightness
M.saturation = constructors.saturation
M.temperature = constructors.temperature
M.rainbow = constructors.rainbow
M.solar = constructors.solar
M.oceanic = constructors.oceanic
M.galaxy = constructors.galaxy

---@param name string
---@return (fun(param: number): IrisEffect)|nil
function M.get(name)
  return constructors[name]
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
  return {
    kind = spec.kind,
    name = spec.name,
    animated = spec.animated,
    params = spec.params or {},
    meta = spec.meta,
    fn = spec.fn,
  }
end

return M
