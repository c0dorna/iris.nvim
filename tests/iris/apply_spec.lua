local fx = require('iris.fx')
local const = require('iris.const.error')

describe('iris.fx.build', function()
  it('builds a scalar effect from a number', function()
    assert.equals(0.4, fx.build('brightness', 0.4).params.factor)
    assert.equals(-0.5, fx.build('temperature', -0.5).params.shift)
  end)

  it('builds a table effect under its primary key', function()
    assert.equals(2, fx.build('rainbow', 2).params.speed)
    assert.equals(0.3, fx.build('galaxy', 0.3).params.density)
  end)

  it('falls back to a visible default when given no value', function()
    assert.equals(0.5, fx.build('brightness').params.factor)
    assert.equals(0.3, fx.build('rainbow').params.speed)
  end)

  it('returns nil for an unknown effect', function()
    assert.is_nil(fx.build('plaid', 1))
  end)

  it('names() lists every effect, sorted, for completion', function()
    local names = fx.names()
    assert.is_true(vim.tbl_contains(names, 'brightness'))
    assert.is_true(vim.tbl_contains(names, 'galaxy'))
    assert.equals('brightness', names[1])
  end)
end)

describe('iris.apply', function()
  local iris

  before_each(function()
    iris = require('iris')
    vim.cmd('only')
    vim.api.nvim_set_hl(0, 'Normal', { fg = 0xffffff })
    require('iris.state').bump_generation()
    iris.setup({ bindings = {} })
  end)

  after_each(function()
    iris.reset()
    iris.setup({})
    require('iris.scheduler').stop()
  end)

  it('paints immediately, without editing config', function()
    local win = vim.api.nvim_get_current_win()
    assert.equals(0, vim.api.nvim_get_hl_ns({ winid = win }))

    iris.apply({ target = 'window', effects = { fx.brightness(0.5) } })

    local ns = vim.api.nvim_get_hl_ns({ winid = win })
    assert.is_true(ns > 0)
    assert.equals(0x7f7f7f, vim.api.nvim_get_hl(ns, { name = 'Normal', link = false }).fg)
  end)

  it('accepts the terse two-argument form', function()
    assert.is_table(iris.apply('window', { fx.brightness(0.5) }))
    assert.equals(1, #iris.applied())
  end)

  it('defaults when to always, since the point is to see it now', function()
    assert.equals('always', iris.apply('window', { fx.brightness(0.5) }).when)
  end)

  it('honours an explicit when', function()
    assert.equals(
      'unfocused',
      iris.apply({ when = 'unfocused', target = 'window', effects = { fx.brightness(0.5) } }).when
    )
  end)

  it('leaves the configured bindings alone', function()
    iris.apply('window', { fx.brightness(0.5) })
    assert.equals(0, #require('iris.config').options.bindings)
  end)

  it('stacks, applying later transients after earlier ones', function()
    iris.apply('window', { fx.brightness(0.5) })
    iris.apply('window', { fx.brightness(0.5) })
    local ns = vim.api.nvim_get_hl_ns({ winid = vim.api.nvim_get_current_win() })
    assert.equals(0x3f3f3f, vim.api.nvim_get_hl(ns, { name = 'Normal', link = false }).fg)
  end)

  it('rejects a missing or unknown target', function()
    assert.is_nil(iris.apply({ effects = { fx.brightness(0.5) } }))
    assert.is_nil(iris.apply('hologram', { fx.brightness(0.5) }))
    assert.equals(0, #iris.applied())
  end)

  it('rejects an empty effect list', function()
    assert.is_nil(iris.apply('window', {}))
    assert.equals(0, #iris.applied())
  end)

  it('starts the scheduler for an animated transient', function()
    iris.apply('window', { fx.rainbow({ period = 1000 }) })
    assert.is_true(require('iris.scheduler').running())
  end)

  it('reset drops them all and repaints', function()
    iris.apply('window', { fx.brightness(0.5) })
    iris.apply('window', { fx.brightness(0.5) })
    assert.equals(2, iris.reset())
    assert.equals(0, #iris.applied())
    assert.equals(0, vim.api.nvim_get_hl_ns({ winid = vim.api.nvim_get_current_win() }))
  end)

  it('setup drops them, so a fresh setup never inherits ad-hoc state', function()
    iris.apply('window', { fx.brightness(0.5) })
    iris.setup({})
    assert.equals(0, #iris.applied())
  end)

  it('reports an unusable effect for the target and does not paint', function()
    assert.is_table(iris.apply('window', { fx.oceanic() }))
    assert.equals(0, vim.api.nvim_get_hl_ns({ winid = vim.api.nvim_get_current_win() }))
  end)

  it('inspect sees transient bindings too', function()
    iris.apply('window', { fx.brightness(0.5) })
    assert.equals(1, #iris.inspect().matched)
  end)

  it('surfaces INVALID_TARGET as the error code for a bad target', function()
    assert.equals(5, const.code.INVALID_TARGET)
  end)
end)

describe('iris.apply refusal', function()
  local iris = require('iris')

  after_each(function()
    iris.reset()
  end)

  -- Refused on the way in rather than on the next frame. A binding that can
  -- never paint would otherwise sit in the applied list reporting itself.
  it('refuses an effect the target has nowhere to send, adding nothing', function()
    assert.is_nil(iris.apply('cursor', { fx.galaxy() }))
    assert.equals(0, #iris.applied())
  end)

  it('accepts one the target can send somewhere else', function()
    assert.is_table(iris.apply('window', { fx.galaxy({ density = 0.1 }) }))
    assert.equals(1, #iris.applied())
  end)

  it('carries a scope through to the binding', function()
    local binding = iris.apply({ target = 'window', channels = { 'fg' }, effects = { fx.brightness(0.5) } })
    assert.same({ 'fg' }, binding.channels)
  end)
end)
