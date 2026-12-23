local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

---How far the adaptive backoff may stretch the interval before giving up on
---catching back up. Eight times a 30 fps budget is about four frames a second,
---slow but still alive.
local MAX_BACKOFF = 8

---The single timer for the whole plugin. Never one per effect.
---@type uv.uv_timer_t|nil
local timer = nil

---Session epoch, stamped once and never cleared. Deliberately not reset by
---`stop`: an animated effect reads elapsed time, so rewinding the clock on a
---stop/start cycle makes the hue visibly snap back mid-cycle.
local epoch = nil
local base_interval = 0
local current_interval = 0
local frame_callback = nil

---@class IrisSchedulerProbe
---@field focused boolean
---@field recording boolean
---@field executing boolean
---@field operator_pending boolean

---Milliseconds since the session epoch. Monotonic: it keeps advancing across
---stop/start cycles so an animation resumes where it left off rather than
---snapping back to the start of its cycle.
---@return number
function M.now()
  return epoch and (vim.uv.now() - epoch) or 0
end

---Drops the epoch. For tests only; production never rewinds the clock.
function M.reset_clock()
  epoch = nil
end

---Cheap probes for the pause predicate. Impure by nature, kept apart from the
---predicate so the decision itself stays testable.
---@return IrisSchedulerProbe
function M.probe()
  return {
    focused = require('iris.state').editor_focused,
    recording = vim.fn.reg_recording() ~= '',
    executing = vim.fn.reg_executing() ~= '',
    operator_pending = vim.fn.mode(true):sub(1, 2) == 'no',
  }
end

---Animating into a window nobody is looking at, or through a macro replay,
---burns CPU for nothing and can visibly slow the macro down.
---@param p IrisSchedulerProbe
---@param pause_on_focus_lost? boolean Defaults to true
---@return boolean
function M.should_pause(p, pause_on_focus_lost)
  if pause_on_focus_lost ~= false and not p.focused then
    return true
  end
  return p.recording or p.executing or p.operator_pending
end

---Adaptive frame budget. Overrun doubles the interval up to a cap; a frame
---that fits halves it back toward base. Converges rather than oscillating,
---and never ticks faster than the configured fps.
---@param base number
---@param elapsed number How long the last frame took, in milliseconds
---@param current number
---@return number
function M.next_interval(base, elapsed, current)
  if elapsed > base then
    return math.min(base * MAX_BACKOFF, current * 2)
  end
  return math.max(base, math.floor(current / 2))
end

---@return boolean
function M.running()
  return timer ~= nil
end

---@return number
function M.interval()
  return current_interval
end

function M.stop()
  if timer ~= nil then
    timer:stop()
    timer:close()
    timer = nil
  end
  base_interval = 0
  current_interval = 0
  frame_callback = nil
end

local function arm()
  timer:stop()
  timer:start(
    current_interval,
    current_interval,
    vim.schedule_wrap(function()
      if timer == nil or M.should_pause(M.probe(), require('iris.config').options.pause_on_focus_lost) then
        return
      end
      local began = vim.uv.hrtime()
      frame_callback()
      local tuned = M.next_interval(base_interval, (vim.uv.hrtime() - began) / 1e6, current_interval)
      if tuned ~= current_interval and timer ~= nil then
        current_interval = tuned
        arm()
      end
    end)
  )
end

---Starts, stops, or retunes the single timer to match what is on screen.
---Idempotent: calling it every refresh is the intended usage.
---@param should_animate boolean
---@param fps number
---@param on_frame fun()
function M.sync(should_animate, fps, on_frame)
  if not should_animate or fps == nil or fps <= 0 then
    return M.stop()
  end

  frame_callback = on_frame
  local wanted = math.max(1, math.floor(1000 / fps))

  if timer ~= nil and wanted == base_interval then
    return
  end

  base_interval = wanted
  current_interval = wanted
  if timer == nil then
    timer = vim.uv.new_timer()
  end
  if epoch == nil then
    epoch = vim.uv.now()
  end
  arm()
end

return M
