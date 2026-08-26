local resolve = require('iris.engine.resolve')
local events = require('iris.const.events')
local const = require('iris.const.error')

local function state(overrides)
  return vim.tbl_extend('force', { focused = true, mode = 'n', filetype = 'lua', floating = false }, overrides or {})
end

describe('iris.engine.resolve', function()
  describe('matches', function()
    it('handles focus conditions', function()
      assert.is_true(resolve.matches('focused', state()))
      assert.is_false(resolve.matches('unfocused', state()))
      assert.is_true(resolve.matches('unfocused', state({ focused = false })))
    end)

    it('handles always and boolean true', function()
      assert.is_true(resolve.matches('always', state()))
      assert.is_true(resolve.matches(true, state()))
    end)

    it('handles mode prefixes', function()
      assert.is_true(resolve.matches('mode:n', state()))
      assert.is_false(resolve.matches('mode:i', state()))
      assert.is_true(resolve.matches('mode:i', state({ mode = 'ic' })))
    end)

    it('handles filetype and floating', function()
      assert.is_true(resolve.matches('filetype:lua', state()))
      assert.is_false(resolve.matches('filetype:rust', state()))
      assert.is_true(resolve.matches('floating', state({ floating = true })))
    end)

    it('accepts a function escape hatch', function()
      assert.is_true(resolve.matches(function(s)
        return s.mode == 'n'
      end, state()))
    end)

    it('composes with all_of, any_of, not_', function()
      assert.is_true(resolve.matches(resolve.all_of('focused', 'mode:n'), state()))
      assert.is_false(resolve.matches(resolve.all_of('focused', 'mode:i'), state()))
      assert.is_true(resolve.matches(resolve.any_of('mode:i', 'filetype:lua'), state()))
      assert.is_true(resolve.matches(resolve.not_('unfocused'), state()))
    end)

    it('raises INVALID_CONDITION on unknown strings', function()
      local ok, err = pcall(resolve.matches, 'sideways', state())
      assert.is_false(ok)
      assert.equals(const.code.INVALID_CONDITION, err.code)
    end)
  end)

  describe('resolve', function()
    local b1 = { when = 'unfocused', target = 'window', effects = {} }
    local b2 = { when = 'always', target = 'window', effects = {} }
    local b3 = { when = 'always', target = 'window', effects = {}, priority = 5 }

    it('returns matches in declaration order', function()
      assert.same({ b1, b2 }, resolve.resolve({ b1, b2 }, state({ focused = false })))
    end)

    it('lets priority override declaration order stably', function()
      assert.same({ b3, b1, b2 }, resolve.resolve({ b1, b2, b3 }, state({ focused = false })))
    end)

    it('skips disabled bindings', function()
      local dead = { when = 'always', target = 'window', effects = {}, disabled = true }
      assert.same({ b2 }, resolve.resolve({ dead, b2 }, state()))
    end)
  end)
end)

describe('iris.const.events', function()
  it('derives the minimal event set from conditions in use', function()
    local evs = events.for_bindings({ { when = 'unfocused', target = 'window', effects = {} } })
    assert.is_true(vim.tbl_contains(evs, 'WinEnter'))
    assert.is_true(vim.tbl_contains(evs, 'FocusLost'))
    assert.is_false(vim.tbl_contains(evs, 'ModeChanged'))
  end)

  it('subscribes ModeChanged only when a mode condition exists', function()
    local evs = events.for_bindings({ { when = 'mode:i', target = 'window', effects = {} } })
    assert.is_true(vim.tbl_contains(evs, 'ModeChanged'))
  end)

  it('subscribes everything for function conditions, which are opaque', function()
    local evs = events.for_bindings({
      {
        when = function()
          return true
        end,
        target = 'window',
        effects = {},
      },
    })
    assert.is_true(vim.tbl_contains(evs, 'ModeChanged'))
    assert.is_true(vim.tbl_contains(evs, 'FileType'))
  end)
end)
