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
  end
  return vim.tbl_keys(set)
end

return M
