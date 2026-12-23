local fx = require('iris.fx')
local color = require('iris.color')

local function at(time, spec, hex)
  return color.rgb_to_hex(spec.fn({ color = color.hex_to_rgb(hex) }, { time = time, phase = 0, target = nil }))
end

describe('iris.fx.rainbow', function()
  it('is an animated recolor spec measured in cycles per second', function()
    local spec = fx.rainbow()
    assert.equals('recolor', spec.kind)
    assert.equals('rainbow', spec.name)
    assert.is_true(spec.animated)
    assert.equals(0.3, spec.params.speed)
  end)

  it('is deterministic for a given injected time', function()
    local spec = fx.rainbow({ speed = 1 })
    assert.equals(at(250, spec, '#ff0000'), at(250, spec, '#ff0000'))
  end)

  -- speed is cycles per second, so speed 1 completes a full rotation in 1000ms
  -- and speed 2 completes two.
  it('completes one hue rotation per second at speed 1', function()
    local spec = fx.rainbow({ speed = 1 })
    assert.equals(at(0, spec, '#3366cc'), at(1000, spec, '#3366cc'))
    assert.equals(at(0, spec, '#3366cc'), at(2000, spec, '#3366cc'))
  end)

  it('goes twice as fast at speed 2', function()
    local fast = fx.rainbow({ speed = 2 })
    assert.equals(at(0, fast, '#3366cc'), at(500, fast, '#3366cc'))
  end)

  -- The abrupt snap seen in the first build came from the scheduler rewinding
  -- its clock, not from the maths. Continuity across the boundary is pinned so
  -- a regression in either place shows up here.
  it('is continuous across the cycle boundary', function()
    local spec = fx.rainbow({ speed = 1 })
    local before = color.rgb_to_hsl(spec.fn({ color = color.hex_to_rgb('#3366cc') }, { time = 995, phase = 0 }))
    local after = color.rgb_to_hsl(spec.fn({ color = color.hex_to_rgb('#3366cc') }, { time = 1005, phase = 0 }))
    local gap = math.abs((after.h - before.h + 180) % 360 - 180)
    assert.is_true(gap < 15)
  end)

  it('is static and not animated at speed 0', function()
    local spec = fx.rainbow({ speed = 0 })
    assert.is_false(spec.animated)
    assert.equals(at(0, spec, '#3366cc'), at(5000, spec, '#3366cc'))
  end)

  it('travels the hue while keeping lightness', function()
    local spec = fx.rainbow({ speed = 1 })
    local base = color.hex_to_rgb('#3366cc')
    local shifted = spec.fn({ color = base }, { time = 500, phase = 0, target = nil })
    local before, after = color.rgb_to_hsl(base), color.rgb_to_hsl(shifted)
    assert.is_true(math.abs(after.l - before.l) < 0.02)
    assert.is_true(math.abs(after.h - before.h) > 90)
  end)

  it('leaves greys grey by default, since they have no hue to travel', function()
    assert.equals('#808080', at(500, fx.rainbow({ speed = 1 }), '#808080'))
  end)

  -- Which is why a white cursor sat perfectly still. The floor gives a grey
  -- something to rotate without affecting colours that already have a hue.
  it('cycles a grey once given a saturation floor', function()
    local spec = fx.rainbow({ speed = 1, min_saturation = 0.8 })
    assert.is_true(at(250, spec, '#ffffff') ~= at(750, spec, '#ffffff'))
  end)

  it('scales the sweep with strength', function()
    local weak = fx.rainbow({ speed = 1, strength = 0.1 })
    local base = color.hex_to_rgb('#3366cc')
    local shifted = weak.fn({ color = base }, { time = 500, phase = 0, target = nil })
    local before, after = color.rgb_to_hsl(base), color.rgb_to_hsl(shifted)
    assert.is_true(math.abs(after.h - before.h) < 30)
  end)

  it('rejects a negative speed', function()
    assert.is_false((pcall(fx.rainbow, { speed = -1 })))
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

-- A partial strength used to sweep part of the wheel and start over, which
-- snapped the hue back by that fraction once every cycle.
describe('iris.fx.rainbow continuity', function()
  for _, strength in ipairs({ 0.25, 0.5, 0.75, 1 }) do
    it(('rotates without a jump at strength %g'):format(strength), function()
      local spec = fx.rainbow({ speed = 1, strength = strength })
      local base = color.hex_to_rgb('#c0a070')
      local previous, worst = nil, 0
      for time = 0, 8000, 20 do
        local hue = color.rgb_to_hsl(spec.fn({ color = base }, { time = time, phase = 0 })).h
        if previous ~= nil then
          worst = math.max(worst, math.abs((hue - previous + 540) % 360 - 180))
        end
        previous = hue
      end
      assert.is_true(worst < 20, 'worst step was ' .. worst .. ' degrees')
    end)
  end
end)
