---Targets that paint text rather than places: `match:<key>`.
---
---One adapter serves every key, the way `groups` serves every named set, so a
---new rule needs config and nothing else. The cells a rule owns are the
---columns its pattern covers on each visible line, which is what lets one
---word carry one effect and another word a different one.
---
---Painting goes through the shared surface painter, so a pattern target gets
---the same run collapsing, the same channel rules and the same restraint
---about transparent cells as every other spatial target. The only thing it
---adds is a column mask.
local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local config = require('iris.config')
local matcher = require('iris.match')
local surface = require('iris.adapters.surface')

---A namespace per key, not one for the adapter.
---
---Every key is served by this one adapter, and `realize` begins by clearing
---its namespace. Sharing one would mean each target wiping the marks of the
---target realized before it, and only the last key in the list would ever
---show.
---@type table<string, number>
local spaces = {}

---Published groups, per key for the same reason: two keys quantizing to the
---same index would otherwise fight over one highlight name.
---@type table<string, table<string, boolean>>
local generated = {}

---@param key string
---@return number
local function space(key)
  if spaces[key] == nil then
    spaces[key] = vim.api.nvim_create_namespace('iris:match:' .. key)
  end
  return spaces[key]
end

---A highlight name can carry letters, digits and underscores, so a key that
---carries anything else is folded rather than refused.
---@param key string
---@return string
local function safe(key)
  return (key:gsub('[^%w_]', '_'))
end

---@param kind? string A `match:<key>` target; without one, the first namespace
---@return number
function M.namespace(kind)
  local key = kind ~= nil and matcher.key_of(kind) or nil
  if key ~= nil then
    return space(key)
  end
  local _, any = next(spaces)
  return any or space('')
end

---@param kind string
---@return string|nil
function M.key_of(kind)
  return matcher.key_of(kind)
end

---Every effect kind lands here, as everywhere: a target says which cells are
---touched, never which effects are allowed.
---@return { recolor: boolean, spatial: boolean }
function M.capabilities()
  return { recolor = true, spatial = true }
end

---The rule a target names, or nil when the key is not configured.
---@param kind string
---@return IrisPatternRule|nil
local function rule_for(kind)
  local key = matcher.key_of(kind)
  if key == nil then
    return nil
  end
  local declared = (config.options.patterns or {})[key]
  if declared == nil then
    return nil
  end
  local parsed_ok, parsed = pcall(matcher.rule, declared)
  return parsed_ok and parsed or nil
end

---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  local key = matcher.key_of(target.kind)
  if key == nil then
    return
  end
  local ns = space(key)
  vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  if not (layer.spatial or layer.recolor) then
    return
  end
  local rule = rule_for(target.kind)
  if rule == nil then
    return
  end
  -- Whether the rule speaks to this file at all is decided once, not per
  -- line: a rule for `.lua` has nothing to say in a Markdown buffer.
  local name = vim.api.nvim_buf_get_name(target.buf)
  local filetype = vim.api.nvim_get_option_value('filetype', { buf = target.buf })
  if not matcher.applies(rule, name, filetype) then
    return
  end

  generated[key] = generated[key] or {}
  surface.paint(target, layer, {
    ns = ns,
    prefix = 'IrisMatch' .. safe(key),
    generated = generated[key],
    over_text = true,
    -- A pattern matches text, and there is none past the end of a line.
    past_text = false,
    point_channel = 'fg',
    columns = function(_, text, visible)
      -- Bounded by the pane, plus one character so a frontier pattern can
      -- still see what follows the last visible column.
      return matcher.columns(text, rule, visible + 1)
    end,
  })
end

---@param target IrisTarget
function M.clear(target)
  if target.buf == nil or not vim.api.nvim_buf_is_valid(target.buf) then
    return
  end
  local key = matcher.key_of(target.kind)
  -- Clearing one key leaves the others alone; clearing without a key, which
  -- is what a target of a kind that no longer exists looks like, clears all.
  for id_key, id in pairs(spaces) do
    if key == nil or id_key == key then
      vim.api.nvim_buf_clear_namespace(target.buf, id, 0, -1)
    end
  end
end

---Releases every group this adapter published, so a reset does not leave them
---behind to be read back as part of the user's theme.
function M.cleanup()
  for _, published in pairs(generated) do
    surface.release(published)
  end
  generated = {}
end

return M
