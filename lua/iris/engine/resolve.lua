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

---Whether a binding with a lifetime is live, and how far through it is.
---
---`once` makes a binding fire rather than hold: when its condition becomes
---true the binding runs for that many seconds and then stops, even though the
---condition still holds. It re-arms when the condition goes false and true
---again, which is what makes "burst on entering insert mode, then settle" a
---binding rather than a timer somebody has to write.
---
---Kept beside `matches` rather than inside it because this is the one part of
---matching that needs memory, and `matches` is a pure predicate over a
---snapshot. The memory is a table the caller owns, keyed by binding.
---@param binding IrisBinding
---@param holds boolean Whether the condition is true right now
---@param now number Milliseconds, from the injected clock
---@param memory table<table, { start: number }>
---@return boolean live
---@return number age 0..1 through the lifetime, 0 for a binding without one
function M.lifetime(binding, holds, now, memory)
  local seconds = binding.once
  if type(seconds) ~= 'number' or seconds <= 0 then
    return holds, 0
  end
  if not holds then
    -- disarmed, so the next rising edge fires it again
    memory[binding] = nil
    return false, 0
  end
  local armed = memory[binding]
  if armed == nil then
    armed = { start = now }
    memory[binding] = armed
  end
  local age = (now - armed.start) / (seconds * 1000)
  if age >= 1 then
    return false, 1
  end
  return true, age
end

---Matched bindings in declaration order, stably reordered by explicit
---`priority` (higher first, default 0). Disabled bindings are skipped: that is
---how a broken custom effect turns its own binding off without touching config.
---
---`life` is optional and carries what a lifetime needs: `now` from the
---injected clock, the caller's `memory`, and an `ages` table this fills in so
---an effect can ask how far through its burst it is.
---@param bindings IrisBinding[]
---@param s IrisTargetState
---@param life? { now: number, memory: table, ages: table }
---@return IrisBinding[]
function M.resolve(bindings, s, life)
  local matched = {}
  for _, binding in ipairs(bindings or {}) do
    if not binding.disabled then
      local holds = M.matches(binding.when, s)
      if life ~= nil then
        local live, age = M.lifetime(binding, holds, life.now, life.memory)
        holds = live
        if live then
          life.ages[binding] = age
        end
      end
      -- With no clock to measure against, a one-shot is judged on its
      -- condition alone rather than never firing.
      if holds then
        matched[#matched + 1] = binding
      end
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
