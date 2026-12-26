local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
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
  -- A named set is one adapter serving every key, so `group:airline` resolves
  -- without anything having to be registered per set.
  if adapter == nil and require('iris.adapters.groups').key_of(kind) ~= nil then
    adapter = registry.groups
  end
  if adapter == nil and require('iris.match').key_of(kind) ~= nil then
    adapter = registry.matches
  end
  if adapter == nil then
    error(error_module.new(const.code.INVALID_TARGET, 'no adapter for target kind: ' .. vim.inspect(kind)))
  end
  return adapter
end

---Which effect kinds a target can express. This is what `capabilities()` was
---built for: it lets the engine refuse a field effect on a recolor-only target
---with a clean error instead of a mystery.
---@param kind string Target kind
---@param effect_kind 'recolor'|'field'|'point'
---@return boolean
function M.accepts(kind, effect_kind)
  local caps = M.get(kind).capabilities()
  if effect_kind == 'recolor' then
    return caps.recolor == true
  end
  return caps.spatial == true
end

---Where a target sends the effects it has no way of expressing itself.
---`window` recolours highlight groups and owns no cells, so anything
---position-driven bound to it paints the pane it names rather than being
---turned away. A target with no entry here refuses what it cannot express.
---@type table<string, string>
local FALLBACK = { window = 'background' }

---Which adapter actually realizes an effect of this kind bound to this target.
---Nil when nothing can: `cursor` is one cell the editor draws itself, so a
---field has nowhere to go.
---@param kind string Target kind as the binding declares it
---@param effect_kind 'recolor'|'field'|'point'
---@return string|nil
function M.route(kind, effect_kind)
  if M.accepts(kind, effect_kind) then
    return kind
  end
  local to = FALLBACK[kind]
  return to ~= nil and M.accepts(to, effect_kind) and to or nil
end

---Hands every adapter that owns global state a chance to give it back.
---Called on reset and disable: `clear` only unpaints one target, while the
---groups adapters publish into the global namespace outlive any single target.
function M.cleanup_all()
  for _, kind in ipairs(M.kinds()) do
    local adapter = registry[kind]
    if adapter ~= nil and type(adapter.cleanup) == 'function' then
      pcall(adapter.cleanup)
    end
  end
end

---Registered kinds, in a stable order so refresh visits adapters predictably.
---Every configured group set is a kind of its own, so a set that stops
---matching is restored rather than left transformed.
---@return string[]
function M.kinds()
  local kinds = { 'window', 'background', 'cells', 'void', 'chrome', 'cursor' }
  local options = require('iris.config').options or {}
  for prefix, declared in pairs({ ['group:'] = options.groups, ['match:'] = options.patterns }) do
    local keys = vim.tbl_keys(declared or {})
    table.sort(keys)
    for _, key in ipairs(keys) do
      kinds[#kinds + 1] = prefix .. key
    end
  end
  return kinds
end

M.register('window', require('iris.adapters.window'))
M.register('background', require('iris.adapters.background'))
M.register('cells', require('iris.adapters.cells'))
M.register('void', require('iris.adapters.void'))
M.register('chrome', require('iris.adapters.chrome'))
M.register('groups', require('iris.adapters.groups'))
M.register('matches', require('iris.adapters.matches'))
M.register('cursor', require('iris.adapters.cursor'))

return M
