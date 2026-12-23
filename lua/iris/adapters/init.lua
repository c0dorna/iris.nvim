local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local const = require('iris.const.error')

---@type table<string, table>
local registry = {}

---The intended growth path: new adapters call this at require time.
---@param kind string
---@param adapter table Must satisfy realize/clear/capabilities
function M.register(kind, adapter)
  registry[kind] = adapter
end

---@param kind string
---@return table adapter
function M.get(kind)
  local adapter = registry[kind]
  if adapter == nil then
    error(error_module.new(const.code.INVALID_TARGET, 'no adapter for target kind: ' .. vim.inspect(kind)))
  end
  return adapter
end

M.register('window', require('iris.adapters.window'))

return M
