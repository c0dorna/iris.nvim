local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')

---@param ... any Conditions that must all hold
function M.all_of(...)
  return { op = 'all', args = { ... } }
end

---@param ... any Conditions of which at least one must hold
function M.any_of(...)
  return { op = 'any', args = { ... } }
end

---@param c any Condition to negate
function M.not_(c)
  return { op = 'not', args = { c } }
end

---Pure predicate evaluation over a state snapshot. No vim API calls in here;
---the snapshot carries everything a condition may read.
---@param when string|boolean|table|function
---@param s IrisTargetState
---@return boolean
function M.matches(when, s)
  if when == true or when == 'always' then
    return true
  end
  if type(when) == 'function' then
    return when(s) == true
  end
  if type(when) == 'table' then
    if when.op == 'all' then
      for _, c in ipairs(when.args) do
        if not M.matches(c, s) then
          return false
        end
      end
      return true
    elseif when.op == 'any' then
      for _, c in ipairs(when.args) do
        if M.matches(c, s) then
          return true
        end
      end
      return false
    elseif when.op == 'not' then
      return not M.matches(when.args[1], s)
    end
  end
  if type(when) == 'string' then
    if when == 'focused' then
      return s.focused
    elseif when == 'unfocused' then
      return not s.focused
    elseif when == 'floating' then
      return s.floating
    end
    local mode = when:match('^mode:(.+)$')
    if mode then
      return vim.startswith(s.mode, mode)
    end
    local ft = when:match('^filetype:(.+)$')
    if ft then
      return s.filetype == ft
    end
  end
  error(error_module.new(const.code.INVALID_CONDITION, 'unknown condition: ' .. vim.inspect(when)))
end

---Matched bindings in declaration order, stably reordered by explicit
---`priority` (higher first, default 0). Disabled bindings are skipped: that is
---how a broken custom effect turns its own binding off without touching config.
---@param bindings IrisBinding[]
---@param s IrisTargetState
---@return IrisBinding[]
function M.resolve(bindings, s)
  local matched = {}
  for _, binding in ipairs(bindings or {}) do
    if not binding.disabled and M.matches(binding.when, s) then
      matched[#matched + 1] = binding
    end
  end
  -- Decoration sort: table.sort is not stable, and declaration order between
  -- equal priorities is user-visible behaviour.
  local decorated = {}
  for i, b in ipairs(matched) do
    decorated[i] = { i = i, b = b }
  end
  table.sort(decorated, function(a, b)
    local pa, pb = a.b.priority or 0, b.b.priority or 0
    if pa ~= pb then
      return pa > pb
    end
    return a.i < b.i
  end)
  for i, d in ipairs(decorated) do
    matched[i] = d.b
  end
  return matched
end

return M
