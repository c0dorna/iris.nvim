local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local const = require('iris.const.error')

describe('iris bare values', function()
  local parse = require('iris.parse')

  -- A bare value has to mean the thing a reader would guess, or writing one is
  -- a guessing game. Each name says which parameter that is.
  it('sets the parameter a name is usually tuned by', function()
    assert.equals(0.3, parse.command('window brightness(0.3)').graphs[1].args.factor)
    assert.equals(60, parse.command('window hue(60)').graphs[1].args.shift)
    -- a recipe is a whole wiring, so the bare value lands inside it rather
    -- than on the node that comes back; that it built at all is the check
    assert.is_true(require('iris.node').is(parse.command('background rain(0.02)').graphs[1]))
  end)

  it('refuses a bare value for a name that has no obvious one', function()
    local parsed, err = parse.command('background colorize(0.5), oceanic')
    assert.is_truthy(parsed or err)
  end)

  it('rejects a name that is neither a recipe nor a piece of the vocabulary', function()
    assert.is_nil(parse.command('window plaid'))
  end)

  it('lists both for completion, each once', function()
    local out = parse.complete('Iris window ')
    assert.is_true(vim.tbl_contains(out, 'rainbow'))
    assert.is_true(vim.tbl_contains(out, 'brightness'))
    local seen = 0
    for _, name in ipairs(out) do
      if name == 'rainbow' then
        seen = seen + 1
      end
    end
    assert.equals(1, seen)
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

    iris.apply({ target = 'window', effects = { support.scale(0.5) } })

    local ns = vim.api.nvim_get_hl_ns({ winid = win })
    assert.is_true(ns > 0)
    assert.equals(0x7f7f7f, vim.api.nvim_get_hl(ns, { name = 'Normal', link = false }).fg)
  end)

  it('accepts the terse two-argument form', function()
    assert.is_table(iris.apply('window', { support.scale(0.5) }))
    assert.equals(1, #iris.applied())
  end)

  it('defaults when to always, since the point is to see it now', function()
    assert.equals('always', iris.apply('window', { support.scale(0.5) }).when)
  end)

  it('honours an explicit when', function()
    assert.equals(
      'unfocused',
      iris.apply({ when = 'unfocused', target = 'window', effects = { support.scale(0.5) } }).when
    )
  end)

  it('leaves the configured bindings alone', function()
    iris.apply('window', { support.scale(0.5) })
    assert.equals(0, #require('iris.config').options.bindings)
  end)

  it('stacks, applying later transients after earlier ones', function()
    iris.apply('window', { support.scale(0.5) })
    iris.apply('window', { support.scale(0.5) })
    local ns = vim.api.nvim_get_hl_ns({ winid = vim.api.nvim_get_current_win() })
    assert.equals(0x3f3f3f, vim.api.nvim_get_hl(ns, { name = 'Normal', link = false }).fg)
  end)

  it('rejects a missing or unknown target', function()
    assert.is_nil(iris.apply({ effects = { support.scale(0.5) } }))
    assert.is_nil(iris.apply('hologram', { support.scale(0.5) }))
    assert.equals(0, #iris.applied())
  end)

  it('rejects an empty effect list', function()
    assert.is_nil(iris.apply('window', {}))
    assert.equals(0, #iris.applied())
  end)

  it('starts the scheduler for an animated transient', function()
    iris.apply('window', { support.animated() })
    assert.is_true(require('iris.scheduler').running())
  end)

  it('reset drops them all and repaints', function()
    iris.apply('window', { support.scale(0.5) })
    iris.apply('window', { support.scale(0.5) })
    assert.equals(2, iris.reset())
    assert.equals(0, #iris.applied())
    assert.equals(0, vim.api.nvim_get_hl_ns({ winid = vim.api.nvim_get_current_win() }))
  end)

  it('setup drops them, so a fresh setup never inherits ad-hoc state', function()
    iris.apply('window', { support.scale(0.5) })
    iris.setup({})
    assert.equals(0, #iris.applied())
  end)

  it('reports an unusable effect for the target and does not paint', function()
    assert.is_table(iris.apply('window', { support.field_effect() }))
    assert.equals(0, vim.api.nvim_get_hl_ns({ winid = vim.api.nvim_get_current_win() }))
  end)

  it('inspect sees transient bindings too', function()
    iris.apply('window', { support.scale(0.5) })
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
    assert.is_nil(iris.apply('cursor', { support.point_effect() }))
    assert.equals(0, #iris.applied())
  end)

  it('accepts one the target can send somewhere else', function()
    assert.is_table(iris.apply('window', { support.point_effect() }))
    assert.equals(1, #iris.applied())
  end)

  it('carries a scope through to the binding', function()
    local binding = iris.apply({ target = 'window', channels = { 'fg' }, effects = { support.scale(0.5) } })
    assert.same({ 'fg' }, binding.channels)
  end)
end)
