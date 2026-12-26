local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

---Named sets of highlight groups, addressable as `group:<key>`. A set is just
---a list of group names, and an entry ending in `*` matches by prefix, so a
---set keeps working when a plugin publishes groups iris has never heard of.
---
---These three ship because they are the ones nobody can look up: the editor's
---own chrome, and whatever the two common statusline plugins paint. Any other
---set is the user's to name.
---@return table<string, string[]>
local function build_groups()
  return {
    chrome = { 'StatusLine', 'StatusLineNC', 'TabLine', 'TabLineFill', 'TabLineSel', 'WinBar', 'WinBarNC' },
    airline = { 'airline_*' },
    lualine = { 'lualine_*' },
  }
end

---iris ships no bindings. Nothing is painted until the user asks for it, which
---is the only defensible default for a plugin that recolours the whole editor.
---@return IrisConfig
local function build_defaults()
  return {
    -- Named text patterns, each addressed as `match:<key>`, so one word can
    -- carry one effect and another word a different one. iris ships none:
    -- what counts as worth highlighting is nobody else's call.
    --   patterns = { todo = { pattern = '%f[%w]TODO%f[%W]', extensions = { 'lua' } } }
    patterns = {},
    enabled = true,
    fps = 30,
    quantize = 64,
    pause_on_focus_lost = true,
    unfocused_fps = nil,
    groups = build_groups(),
    bindings = {},
  }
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
  -- `chrome_groups` named the one set that existed before sets were named.
  if options.chrome_groups ~= nil then
    merged.groups = merged.groups or {}
    merged.groups.chrome = vim.deepcopy(options.chrome_groups)
  end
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
