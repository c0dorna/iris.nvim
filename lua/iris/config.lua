local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

---Built lazily so `iris.config` never requires `iris.fx` at module scope.
---@return IrisBinding[]
local function default_bindings()
  local fx = require('iris.fx')
  return { { when = 'unfocused', target = 'window', effects = { fx.brightness(0.5), fx.saturation(0.5) } } }
end

---@return IrisConfig
local function build_defaults()
  return { enabled = true, fps = 30, quantize = 64, bindings = default_bindings() }
end

---@return IrisConfig
function M.defaults()
  return build_defaults()
end

---Replaces `merged[k]` wholesale wherever `options[k]` is list-like, walking
---nested tables. `vim.tbl_deep_extend` merges arrays index by index, so a
---shorter user list would silently inherit the tail of the default. iris has
---enough list-valued config that wholesale replacement is the rule, not a
---special case.
---@param merged table
---@param base table|nil
---@param options table
local function replace_lists(merged, base, options)
  for k, v in pairs(options) do
    if type(v) == 'table' then
      local base_v = type(base) == 'table' and base[k] or nil
      if vim.islist(v) and (next(v) ~= nil or vim.islist(base_v or {})) then
        merged[k] = vim.deepcopy(v)
      elseif type(merged[k]) == 'table' then
        replace_lists(merged[k], base_v, v)
      end
    end
  end
end

---@param base IrisConfig
---@param options IrisConfig|nil
---@return IrisConfig
local function merge(base, options)
  options = options or {}
  local merged = vim.tbl_deep_extend('force', vim.deepcopy(base), options)
  replace_lists(merged, base, options)
  return merged
end

---Live at require time. `iris.refresh()` reads this directly, which is what
---makes it safe to call at any point in startup: there is no deferred
---derivation step that could leave it half-built (the tint.nvim failure shape).
---@type IrisConfig
M.options = build_defaults()

---Replaces the active configuration, starting over from the defaults.
---@param options IrisConfig|nil
---@return IrisConfig options The resulting configuration
function M.setup(options)
  M.options = merge(build_defaults(), options)
  return M.options
end

---Merges `options` into the active configuration, keeping what is already set.
---@param options IrisConfig|nil
---@return IrisConfig options The resulting configuration
function M.extend(options)
  M.options = merge(M.options or build_defaults(), options)
  return M.options
end

return M
