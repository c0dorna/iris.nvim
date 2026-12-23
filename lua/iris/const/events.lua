local M = {}

---Events every iris session needs regardless of conditions: target lifecycle
---and base-palette invalidation.
---@type string[]
M.base = { 'WinNew', 'WinClosed', 'ColorScheme' }

---Autocmd events each condition family depends on. Function conditions are
---opaque, so they subscribe the union of everything here.
---@type table<string, string[]>
M.condition_events = {
  focused = { 'WinEnter', 'WinLeave', 'FocusGained', 'FocusLost' },
  unfocused = { 'WinEnter', 'WinLeave', 'FocusGained', 'FocusLost' },
  mode = { 'ModeChanged' },
  filetype = { 'FileType' },
  floating = { 'WinNew', 'WinResized' },
  always = {},
}

---A spatial layer is a function of the viewport and the buffer text, so those
---targets need to hear about scrolling, resizing, and edits. A recolor-only
---config never subscribes any of this.
---@type string[]
M.spatial_events = { 'WinScrolled', 'WinResized', 'TextChanged', 'TextChangedI' }

---@type table<string, boolean>
M.spatial_targets = { background = true, cells = true, void = true }

---Whether a binding paints by position, whatever target it names. A field or
---point effect bound to `window` is realized on the pane it names, so it needs
---to hear about scrolling just as one bound to `background` does.
---@param binding IrisBinding
---@return boolean
local function is_spatial(binding)
  if M.spatial_targets[binding.target] then
    return true
  end
  for _, effect in ipairs(binding.effects or {}) do
    if effect.kind == 'field' or effect.kind == 'point' then
      return true
    end
  end
  return false
end

---Events a target kind needs regardless of its condition. The cursor is the
---interesting case: `target = 'cursor'` is almost always mode-sensitive, so the
---target alone is reason enough to want ModeChanged.
---@type table<string, string[]>
M.target_events = {
  cursor = { 'ModeChanged' },
  chrome = { 'WinEnter', 'WinResized' },
}

---@param when any
---@param into table<string, boolean>
local function collect(when, into)
  if type(when) == 'function' then
    for _, evs in pairs(M.condition_events) do
      for _, e in ipairs(evs) do
        into[e] = true
      end
    end
  elseif type(when) == 'table' and when.op then
    for _, c in ipairs(when.args) do
      collect(c, into)
    end
  elseif type(when) == 'string' then
    local family = when:match('^(%a+):') or when
    for _, e in ipairs(M.condition_events[family] or {}) do
      into[e] = true
    end
  end
end

---The minimal autocmd set for the bindings in use. Declare no mode: condition
---and ModeChanged is never subscribed.
---@param bindings IrisBinding[]
---@return string[]
function M.for_bindings(bindings)
  local set = {}
  for _, b in ipairs(bindings or {}) do
    collect(b.when, set)
    if is_spatial(b) then
      for _, e in ipairs(M.spatial_events) do
        set[e] = true
      end
    end
    for _, e in ipairs(M.target_events[b.target] or {}) do
      set[e] = true
    end
  end
  return vim.tbl_keys(set)
end

return M
