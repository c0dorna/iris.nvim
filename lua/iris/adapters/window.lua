local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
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

---@param ns number
---@param layer IrisLayer
local function paint(ns, layer)
  for name, def in pairs(state.hl_snapshot()) do
    if def.link ~= nil then
      vim.api.nvim_set_hl(ns, name, { link = def.link })
    else
      local resolved = layer:for_group(name)
      -- An empty group is left out rather than written empty: an empty NormalNC
      -- here would win over this namespace's Normal in a window without focus.
      if resolved ~= nil and next(resolved) ~= nil then
        vim.api.nvim_set_hl(ns, name, resolved)
      end
    end
  end
end

---An animated layer keeps a stable key on purpose: the window stays pointed at
---one namespace and iris repaints that namespace's groups every frame. Keying
---by time instead would allocate a namespace per frame and leak thousands.
---@param layer IrisLayer
---@return number ns
local function ensure_namespace(layer)
  local key = layer.key .. ':' .. state.generation
  local ns = painted[key]
  if ns == nil then
    ns = vim.api.nvim_create_namespace('iris:' .. key)
    painted[key] = ns
    paint(ns, layer)
  elseif layer.animated then
    paint(ns, layer)
  end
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

---Forgets every painted namespace, so the next realize repaints from the
---current base rather than reusing a namespace painted under an older one.
function M.cleanup()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_set_hl_ns(win, 0)
    end
  end
  painted = {}
end

return M
