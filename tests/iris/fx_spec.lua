local fx = require('iris.fx')
local color = require('iris.color')
local const = require('iris.const.error')

local ctx = { time = 0, phase = 0, target = nil }

describe('iris.fx', function()
  it('returns an inspectable spec table', function()
    local spec = fx.brightness(0.5)
    assert.equals('recolor', spec.kind)
    assert.equals('brightness', spec.name)
    assert.same({ factor = 0.5 }, spec.params)
    assert.is_function(spec.fn)
    assert.is_table(spec.meta.factor)
  end)

  it('brightness scales multiplicatively', function()
    local out = fx.brightness(0.5).fn({ color = color.hex_to_rgb('#ffffff') }, ctx)
    assert.equals('#7f7f7f', color.rgb_to_hex(out))
  end)

  it('saturation pulls toward luma grey', function()
    local out = fx.saturation(0).fn({ color = color.hex_to_rgb('#ff0000') }, ctx)
    assert.equals(out.r, out.g)
  end)

  it('temperature warms', function()
    local out = fx.temperature(1).fn({ color = { r = 100, g = 100, b = 100 } }, ctx)
    assert.is_true(out.r > 100 and out.b < 100)
  end)

  it('rejects a non-numeric factor with INVALID_EFFECT', function()
    local ok, err = pcall(fx.brightness, 'half')
    assert.is_false(ok)
    assert.equals(const.code.INVALID_EFFECT, err.code)
  end)

  it('rejects a negative brightness factor', function()
    local ok, err = pcall(fx.brightness, -1)
    assert.is_false(ok)
    assert.equals(const.code.INVALID_EFFECT, err.code)
  end)

  it('custom validates the spec shape', function()
    local ok, err = pcall(fx.custom, { name = 'plaid' })
    assert.is_false(ok)
    assert.equals(const.code.INVALID_EFFECT, err.code)

    local spec = fx.custom({
      kind = 'recolor',
      name = 'plaid',
      fn = function(sample)
        return sample.color
      end,
    })
    assert.same({}, spec.params)
  end)

  it('looks constructors up by name for tune', function()
    assert.is_function(fx.get('brightness'))
    assert.is_nil(fx.get('nope'))
    assert.equals(0.7, fx.get('brightness')(0.7).params.factor)
  end)
end)
