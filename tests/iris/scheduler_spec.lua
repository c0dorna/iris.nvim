local scheduler = require('iris.scheduler')

local function probe(overrides)
  return vim.tbl_extend(
    'force',
    { focused = true, recording = false, executing = false, operator_pending = false },
    overrides or {}
  )
end

describe('iris.scheduler', function()
  after_each(function()
    scheduler.stop()
  end)

  describe('should_pause', function()
    it('runs when nothing is in the way', function()
      assert.is_false(scheduler.should_pause(probe()))
    end)

    it('pauses when the editor lost focus', function()
      assert.is_true(scheduler.should_pause(probe({ focused = false })))
    end)

    it('keeps running unfocused when the user opts out of pausing', function()
      assert.is_false(scheduler.should_pause(probe({ focused = false }), false))
    end)

    it('pauses while a macro records or executes', function()
      assert.is_true(scheduler.should_pause(probe({ recording = true })))
      assert.is_true(scheduler.should_pause(probe({ executing = true })))
    end)

    it('pauses in operator-pending state', function()
      assert.is_true(scheduler.should_pause(probe({ operator_pending = true })))
    end)
  end)

  describe('next_interval', function()
    it('stays at base while frames fit', function()
      assert.equals(33, scheduler.next_interval(33, 5, 33))
    end)

    it('backs off when a frame overruns', function()
      assert.equals(66, scheduler.next_interval(33, 50, 33))
    end)

    it('caps the backoff at eight times base', function()
      assert.equals(264, scheduler.next_interval(33, 5000, 264))
    end)

    it('recovers toward base once frames fit again', function()
      assert.equals(66, scheduler.next_interval(33, 5, 132))
      assert.equals(33, scheduler.next_interval(33, 5, 66))
    end)
  end)

  describe('sync', function()
    it('does not start a timer when nothing animates', function()
      scheduler.sync(false, 30, function() end)
      assert.is_false(scheduler.running())
    end)

    it('does not start a timer at fps 0', function()
      scheduler.sync(true, 0, function() end)
      assert.is_false(scheduler.running())
    end)

    it('starts one timer for an animated binding', function()
      scheduler.sync(true, 30, function() end)
      assert.is_true(scheduler.running())
      assert.equals(33, scheduler.interval())
    end)

    it('is idempotent, never stacking timers', function()
      local fn = function() end
      scheduler.sync(true, 30, fn)
      scheduler.sync(true, 30, fn)
      assert.is_true(scheduler.running())
    end)

    it('stops when animation is no longer needed', function()
      scheduler.sync(true, 30, function() end)
      scheduler.sync(false, 30, function() end)
      assert.is_false(scheduler.running())
    end)

    it('retunes the interval when fps changes', function()
      scheduler.sync(true, 30, function() end)
      scheduler.sync(true, 10, function() end)
      assert.equals(100, scheduler.interval())
    end)

    -- Monotonic on purpose. An animated effect reads elapsed time, so rewinding
    -- the clock on a stop/start cycle makes the hue visibly snap mid-cycle.
    it('advances the clock and never rewinds it across a stop', function()
      scheduler.reset_clock()
      assert.equals(0, scheduler.now())
      scheduler.sync(true, 30, function() end)
      vim.wait(100, function()
        return scheduler.now() > 0
      end)
      local running = scheduler.now()
      assert.is_true(running > 0)

      scheduler.stop()
      assert.is_true(scheduler.now() >= running)

      scheduler.sync(true, 30, function() end)
      assert.is_true(scheduler.now() >= running)
    end)

    it('actually fires the callback', function()
      local frames = 0
      scheduler.sync(true, 60, function()
        frames = frames + 1
      end)
      vim.wait(500, function()
        return frames >= 2
      end)
      assert.is_true(frames >= 2)
    end)
  end)
end)
