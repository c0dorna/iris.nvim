local fx = require('iris.fx')
local const = require('iris.const.error')

-- iris ships no effects any more: a look is a wiring of nodes, and the looks
-- that used to live here are in `iris.recipes`. What survives is the escape
-- hatch an outside plugin uses to supply its own function and get back the
-- effect object iris composes. That object is a public contract, so it stays
-- tested even though nothing inside iris builds one.
describe('iris.fx', function()
  it('ships no catalogue', function()
    assert.same({}, fx.names())
    assert.is_nil(fx.get('brightness'))
    assert.is_nil(fx.build('oceanic', 0.5))
  end)

  it('rejects a spec missing a kind, a name or a function', function()
    for _, bad in ipairs({
      { name = 'plaid' },
      { kind = 'recolor', name = 'plaid' },
      { kind = 'plaid', name = 'plaid', fn = function() end },
      { kind = 'recolor', fn = function() end },
    }) do
      local ok, err = pcall(fx.custom, bad)
      assert.is_false(ok)
      assert.equals(const.code.INVALID_EFFECT, err.code)
    end
  end)

  it('returns the shape the engine and outside plugins rely on', function()
    local spec = fx.custom({
      kind = 'field',
      name = 'plaid',
      animated = true,
      positional = true,
      blend = 'screen',
      alpha = 0.4,
      params = { size = 3 },
      fn = function(sample)
        return sample.color
      end,
    })
    assert.equals('field', spec.kind)
    assert.equals('plaid', spec.name)
    assert.is_true(spec.animated)
    assert.is_true(spec.positional)
    assert.equals('screen', spec.blend)
    assert.equals(0.4, spec.alpha)
    assert.same({ size = 3 }, spec.params)
    assert.is_function(spec.fn)
  end)

  it('defaults params to an empty table rather than nil', function()
    local spec = fx.custom({
      kind = 'recolor',
      name = 'plaid',
      fn = function(sample)
        return sample.color
      end,
    })
    assert.same({}, spec.params)
  end)

  -- blend and alpha are how a field or point says what it composites onto.
  -- Dropping them would leave a custom effect unable to say what every one
  -- that used to ship here could.
  it('carries blend and alpha through rather than dropping them', function()
    local spec = fx.custom({
      kind = 'point',
      name = 'plaid',
      blend = 'multiply',
      alpha = 0.25,
      fn = function()
        return nil
      end,
    })
    assert.equals('multiply', spec.blend)
    assert.equals(0.25, spec.alpha)
  end)
end)
