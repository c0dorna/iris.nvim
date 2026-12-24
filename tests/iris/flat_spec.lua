local n = require('iris.node')
local color = require('iris.color')
local graph = require('iris.engine.graph')

---Runs a wiring over one colour. These are all position blind, so one cell is
---the whole story.
---@param wiring IrisNode
---@param hex string
---@return string hex
local function apply(wiring, hex)
  local probe = { color = color.hex_to_rgb(hex), transparent = false }
  local out = graph.run(graph.compile(wiring), {
    time = 0,
    width = 10,
    height = 2,
    top = 1,
    bottom = 2,
    rows = { 1, 2 },
    probe = probe,
    under = function()
      return probe.color
    end,
  })
  return color.rgb_to_hex(out.at(1, 1))
end

---@param hex string
---@return table
local function hsl(hex)
  return color.rgb_to_hsl(color.hex_to_rgb(hex))
end

describe('iris hue', function()
  it('rotates hue by the given degrees, keeping saturation and lightness', function()
    local before = hsl('#3366cc')
    local after = hsl(apply(n.hue({ shift = 60 }), '#3366cc'))
    assert.is_true(math.abs((after.h - before.h) % 360 - 60) < 2)
    assert.is_true(math.abs(after.s - before.s) < 0.03)
    assert.is_true(math.abs(after.l - before.l) < 0.02)
  end)

  it('accepts a negative shift', function()
    local before = hsl('#3366cc')
    local after = hsl(apply(n.hue({ shift = -40 }), '#3366cc'))
    assert.is_true(math.abs((before.h - after.h) % 360 - 40) < 2)
  end)

  it('leaves a grey alone, since it has no hue', function()
    assert.equals('#808080', apply(n.hue({ shift = 120 }), '#808080'))
  end)

  it('is static unless something animated drives it', function()
    assert.is_false(graph.compile(n.hue({ shift = 60 })).animated)
  end)
end)

describe('iris toward', function()
  it('moves hue a fraction of the way toward a target', function()
    local half = hsl(apply(n.toward({ hue = 120, amount = 0.5 }), '#cc2222'))
    assert.is_true(half.h > 20 and half.h < 100)
  end)

  it('lands exactly on the target hue at amount 1', function()
    local full = hsl(apply(n.toward({ hue = 120, amount = 1 }), '#cc2222'))
    assert.is_true(math.abs(full.h - 120) < 2)
  end)

  it('is identity at amount 0', function()
    assert.equals('#cc2222', apply(n.toward({ hue = 120, amount = 0 }), '#cc2222'))
  end)

  it('takes the short way round the wheel', function()
    -- from 10 degrees to 340: backwards through magenta, never forward
    -- through green, which would pass through every hue on the way
    local start = color.rgb_to_hex(color.hsl_to_rgb({ h = 10, s = 0.7, l = 0.5 }))
    local out = hsl(apply(n.toward({ hue = 340, amount = 0.5 }), start))
    assert.is_true(out.h > 340 or out.h < 20, 'ended at ' .. out.h)
  end)

  it('moves saturation and lightness toward a target', function()
    local grey = hsl(apply(n.toward({ saturation = 0, amount = 1 }), '#cc2222'))
    assert.is_true(grey.s < 0.02)
    local lighter = hsl(apply(n.toward({ lightness = 0.9, amount = 1 }), '#cc2222'))
    assert.is_true(math.abs(lighter.l - 0.9) < 0.02)
  end)

  it('moves the whole colour toward another colour', function()
    assert.equals('#0000ff', apply(n.toward({ to = '#0000ff', amount = 1 }), '#cc2222'))
  end)

  it('chains, so two axes are two links rather than one hidden move', function()
    local chained = n.toward({ saturation = 0, amount = 1, color = n.toward({ lightness = 0.2, amount = 1 }) })
    local out = hsl(apply(chained, '#cc2222'))
    assert.is_true(out.s < 0.02)
    assert.is_true(math.abs(out.l - 0.2) < 0.03)
  end)
end)
