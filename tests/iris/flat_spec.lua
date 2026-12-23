local fx = require('iris.fx')
local color = require('iris.color')

local function apply(spec, hex)
  return color.rgb_to_hex(spec.fn({ color = color.hex_to_rgb(hex) }, { time = 0, phase = 0, target = nil }))
end

local function hsl(hex)
  return color.rgb_to_hsl(color.hex_to_rgb(hex))
end

describe('iris.fx.hue', function()
  it('is a static recolor spec', function()
    local spec = fx.hue(60)
    assert.equals('recolor', spec.kind)
    assert.equals('hue', spec.name)
    assert.is_nil(spec.animated)
    assert.equals(60, spec.params.shift)
  end)

  it('rotates hue by the given degrees, keeping saturation and lightness', function()
    local before = hsl('#3366cc')
    local after = hsl(apply(fx.hue(60), '#3366cc'))
    assert.is_true(math.abs((after.h - before.h) % 360 - 60) < 2)
    assert.is_true(math.abs(after.s - before.s) < 0.03)
    assert.is_true(math.abs(after.l - before.l) < 0.02)
  end)

  it('accepts a negative shift', function()
    local before = hsl('#3366cc')
    local after = hsl(apply(fx.hue(-60), '#3366cc'))
    assert.is_true(math.abs((before.h - after.h) % 360 - 60) < 2)
  end)

  it('leaves a grey alone, since it has no hue', function()
    assert.equals('#808080', apply(fx.hue(120), '#808080'))
  end)

  it('rejects a non-numeric shift', function()
    assert.is_false((pcall(fx.hue, 'left')))
  end)
end)

describe('iris.fx.toward', function()
  it('moves hue a fraction of the way toward a target', function()
    -- #cc3333 sits near hue 0; pulling halfway to 120 should land near 60.
    local after = hsl(apply(fx.toward({ hue = 120, amount = 0.5 }), '#cc3333'))
    assert.is_true(math.abs(after.h - 60) < 6)
  end)

  it('lands exactly on the target hue at amount 1', function()
    local after = hsl(apply(fx.toward({ hue = 120, amount = 1 }), '#cc3333'))
    assert.is_true(math.abs(after.h - 120) < 3)
  end)

  it('is identity at amount 0', function()
    assert.equals('#cc3333', apply(fx.toward({ hue = 120, amount = 0 }), '#cc3333'))
  end)

  -- Going the long way round makes the colour look like it is fleeing the
  -- target rather than approaching it.
  it('takes the short way round the wheel', function()
    -- From hue 350 toward 10 is +20, not -340.
    local before = hsl('#cc3355')
    local after = hsl(apply(fx.toward({ hue = 10, amount = 1 }), '#cc3355'))
    assert.is_true(before.h > 300)
    assert.is_true(math.abs(after.h - 10) < 4)
  end)

  it('moves saturation and lightness toward a target', function()
    local grey = hsl(apply(fx.toward({ saturation = 0, amount = 1 }), '#cc3333'))
    assert.is_true(grey.s < 0.02)

    local darker = hsl(apply(fx.toward({ lightness = 0, amount = 0.5 }), '#cc3333'))
    assert.is_true(darker.l < hsl('#cc3333').l)
  end)

  it('moves the whole colour toward another colour', function()
    assert.equals('#7f7f7f', apply(fx.toward({ color = '#000000', amount = 0.5 }), '#ffffff'))
  end)

  it('defaults amount to a half', function()
    assert.equals(0.5, fx.toward({ hue = 120 }).params.amount)
  end)

  it('rejects zero or several properties, and a bad amount', function()
    assert.is_false((pcall(fx.toward, {})))
    assert.is_false((pcall(fx.toward, { hue = 120, saturation = 1 })))
    assert.is_false((pcall(fx.toward, { hue = 120, amount = 2 })))
    assert.is_false((pcall(fx.toward, { color = 'red' })))
  end)
end)

describe('iris.noise', function()
  local noise = require('iris.noise')

  it('is deterministic', function()
    assert.equals(noise.value(1.5, 2.5), noise.value(1.5, 2.5))
    assert.equals(noise.fbm(1.5, 2.5, 4), noise.fbm(1.5, 2.5, 4))
  end)

  it('stays within 0..1', function()
    for x = 0, 40 do
      local v = noise.fbm(x * 0.37, x * 0.71, 4)
      assert.is_true(v >= 0 and v <= 1)
    end
  end)

  it('is smooth: nearby points differ less than distant ones', function()
    local near = math.abs(noise.value(3.00, 3.0) - noise.value(3.02, 3.0))
    local far = math.abs(noise.value(3.00, 3.0) - noise.value(3.50, 3.0))
    assert.is_true(near < far)
  end)

  it('actually varies across the field', function()
    local seen = {}
    for i = 0, 30 do
      seen[string.format('%.3f', noise.fbm(i * 0.6, i * 0.9, 3))] = true
    end
    assert.is_true(vim.tbl_count(seen) > 20)
  end)
end)
