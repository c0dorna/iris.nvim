local fx = require('iris.fx')
local color = require('iris.color')

local function at(time, spec, hex)
  return color.rgb_to_hex(spec.fn({ color = color.hex_to_rgb(hex) }, { time = time, phase = 0, target = nil }))
end

describe('iris.fx.rainbow', function()
  it('is an animated recolor spec', function()
    local spec = fx.rainbow()
    assert.equals('recolor', spec.kind)
    assert.equals('rainbow', spec.name)
    assert.is_true(spec.animated)
    assert.equals(2000, spec.params.period)
  end)

  it('is deterministic for a given injected time', function()
    local spec = fx.rainbow({ period = 1000 })
    assert.equals(at(250, spec, '#ff0000'), at(250, spec, '#ff0000'))
  end)

  it('returns to the base colour after a full period', function()
    local spec = fx.rainbow({ period = 1000 })
    assert.equals(at(0, spec, '#ff0000'), at(1000, spec, '#ff0000'))
  end)

  it('travels the hue while keeping lightness', function()
    local spec = fx.rainbow({ period = 1000 })
    local base = color.hex_to_rgb('#3366cc')
    local shifted = spec.fn({ color = base }, { time = 500, phase = 0, target = nil })
    local before, after = color.rgb_to_hsl(base), color.rgb_to_hsl(shifted)
    assert.is_true(math.abs(after.l - before.l) < 0.02)
    assert.is_true(math.abs(after.h - before.h) > 90)
  end)

  it('leaves greys grey, since they have no hue to travel', function()
    local spec = fx.rainbow({ period = 1000 })
    assert.equals('#808080', at(500, spec, '#808080'))
  end)

  it('scales the sweep with strength', function()
    local weak = fx.rainbow({ period = 1000, strength = 0.1 })
    local base = color.hex_to_rgb('#3366cc')
    local shifted = weak.fn({ color = base }, { time = 500, phase = 0, target = nil })
    local before, after = color.rgb_to_hsl(base), color.rgb_to_hsl(shifted)
    assert.is_true(math.abs(after.h - before.h) < 30)
  end)

  it('rejects a non-positive period', function()
    assert.is_false((pcall(fx.rainbow, { period = 0 })))
  end)

  it('passes animated through custom()', function()
    assert.is_true(fx.custom({
      kind = 'recolor',
      name = 'x',
      animated = true,
      fn = function(s)
        return s.color
      end,
    }).animated)
  end)
end)
