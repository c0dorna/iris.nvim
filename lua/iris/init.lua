local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local api_ok, api_or_err = pcall(require, 'iris.api')
if not api_ok then
  return error_module.throw(api_or_err)
end

local api = api_or_err

---Replaces the configuration, wires autocmds, and repaints.
M.setup = api.setup

---Merges into the configuration, rewires, and repaints.
M.extend = api.extend

M.enable = api.enable
M.disable = api.disable
M.toggle = api.toggle

---Recomputes all targets. Idempotent, and safe at any point in startup.
M.refresh = api.refresh

---Matched bindings and resolved colours for a target.
M.inspect = api.inspect

---Applies a binding right now, in the same shape a config binding takes.
M.apply = api.apply

---The bindings currently added through `apply`.
M.applied = api.applied

---Drops every binding added through `apply`.
M.reset = api.reset

---A layer built from the matching chrome bindings, for statusline integrations.
M.chrome_layer = api.chrome_layer

---Condition combinators: all_of, any_of, not_.
M.when = api.when

return M
