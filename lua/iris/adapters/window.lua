local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local state = require('iris.state')

---Namespaces already painted, keyed by layer.key plus colorscheme generation.
---Repainting an identical layer is a no-op; a ColorScheme bump changes the key
---and abandons the old namespace (bounded: one per distinct binding set per
---generation, and stale generations are garbage no window points at).
---@type table<string, number>
local painted = {}

---@return { recolor: boolean, spatial: boolean }
function M.capabilities()
  return { recolor = true, spatial = false }
end

---@param layer IrisLayer
---@return number ns
local function ensure_namespace(layer)
  local key = layer.key .. ':' .. state.generation
  if painted[key] then
    return painted[key]
  end
  local ns = vim.api.nvim_create_namespace('iris:' .. key)
  for name, def in pairs(state.hl_snapshot()) do
    if def.link ~= nil then
      vim.api.nvim_set_hl(ns, name, { link = def.link })
    else
      local resolved = layer:for_group(name)
      if resolved ~= nil then
        vim.api.nvim_set_hl(ns, name, resolved)
      end
    end
  end
  painted[key] = ns
  return ns
end

---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  vim.api.nvim_win_set_hl_ns(target.win, ensure_namespace(layer))
end

---@param target IrisTarget
function M.clear(target)
  if vim.api.nvim_win_is_valid(target.win) then
    vim.api.nvim_win_set_hl_ns(target.win, 0)
  end
end

return M
