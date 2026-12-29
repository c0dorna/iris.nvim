local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local config = require('iris.config')

---Channels transformed on a group, when the group carries them.
local CHANNELS = { 'fg', 'bg', 'sp' }

---Pristine definitions, captured the first time iris touches a group, keyed by
---set and then by group. Mandatory rather than tidy: a named set is written
---into the global namespace, which is also where it is read from, so each
---frame has to transform from a saved copy. Transforming the live value
---compounds every frame and fades the group to black. Reading the shared
---highlight snapshot instead only appears to work, since it is memoized per
---colorscheme generation and starts returning already-transformed values the
---moment a ColorScheme bumps it.
---@type table<string, table<string, table>>
local original = {}

---The set a target names, from `group:<key>`.
---@param kind string
---@return string|nil
function M.key_of(kind)
  return type(kind) == 'string' and kind:match('^group:(.+)$') or nil
end

---Group names in a set. An entry ending in `*` matches by prefix and is
---expanded against what is actually loaded, so `airline_*` covers whatever a
---statusline plugin happens to publish.
---@param key string
---@return string[]
function M.members(key)
  local patterns = (config.options.groups or {})[key] or {}
  local names, exact = {}, {}
  local prefixes = {}
  for _, pattern in ipairs(patterns) do
    local prefix = pattern:match('^(.*)%*$')
    if prefix ~= nil then
      prefixes[#prefixes + 1] = prefix
    elseif not exact[pattern] then
      exact[pattern] = true
      names[#names + 1] = pattern
    end
  end

  if #prefixes > 0 then
    for name in pairs(vim.api.nvim_get_hl(0, {})) do
      if not exact[name] then
        for _, prefix in ipairs(prefixes) do
          if vim.startswith(name, prefix) then
            exact[name] = true
            names[#names + 1] = name
            break
          end
        end
      end
    end
  end

  table.sort(names)
  return names
end

---@return { recolor: boolean, spatial: boolean }
function M.capabilities()
  return { recolor = true, spatial = false }
end

---Transforms every group in a set, each from its pristine definition.
---@param key string
---@param layer IrisLayer
function M.recolor(key, layer)
  local saved = original[key] or {}
  original[key] = saved
  for _, name in ipairs(M.members(key)) do
    if saved[name] == nil then
      local found = vim.api.nvim_get_hl(0, { name = name, link = false })
      -- Undefined yet: writing it would define it empty, and a plugin's later
      -- `default = true` definition would then never land. Read again next frame.
      -- `default` itself is dropped, or every write here would be ignored.
      found.default = nil
      saved[name] = next(found) ~= nil and found or nil
    end
    local def = vim.deepcopy(saved[name])
    if def ~= nil and def.link == nil then
      for _, channel in ipairs(CHANNELS) do
        if type(def[channel]) == 'number' then
          def[channel] = color.rgb_to_num(layer:transform_color(color.num_to_rgb(def[channel]), name, channel))
        end
      end
      vim.api.nvim_set_hl(0, name, def)
    end
  end
end

---Puts a set back exactly as it was found.
---@param key string
function M.restore(key)
  for name, def in pairs(original[key] or {}) do
    vim.api.nvim_set_hl(0, name, def)
  end
  original[key] = nil
end

---A named set is editor-level: the groups live in the global namespace, so
---this acts for the current window only. Realizing it per window would make
---each window's clear undo the previous one's realize.
---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  if target.win ~= vim.api.nvim_get_current_win() then
    return
  end
  local key = M.key_of(target.kind)
  if key ~= nil then
    M.recolor(key, layer)
  end
end

---@param target IrisTarget
function M.clear(target)
  if target.win ~= vim.api.nvim_get_current_win() then
    return
  end
  local key = M.key_of(target.kind)
  if key ~= nil then
    M.restore(key)
  end
end

---Unlike `clear` this ignores which window is current, because a reset has to
---land even if focus moved since the paint.
function M.cleanup()
  for key in pairs(original) do
    M.restore(key)
  end
  original = {}
end

return M
