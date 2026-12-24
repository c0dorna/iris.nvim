local n = require('iris.node')
local color = require('iris.color')
local graph = require('iris.engine.graph')
local recipes = require('iris.recipes')

---@param time number seconds
---@param under table|nil
---@return table
local function ctx(time, under)
  local probe = { color = under or color.hex_to_rgb('#c84a32'), transparent = false }
  return {
    time = time,
    width = 80,
    height = 24,
    top = 1,
    bottom = 24,
    rows = { 1 },
    probe = probe,
    under = function()
      return probe.color
    end,
  }
end

---@param wiring IrisNode
---@param time number
---@param under table|nil
---@return table hsl
local function hsl_at(wiring, time, under)
  return color.rgb_to_hsl(graph.run(graph.compile(wiring), ctx(time, under)).at(1, 1))
end

---Shortest distance between two hues, in degrees.
---@param a number
---@param b number
---@return number
local function apart(a, b)
  local d = math.abs((a - b) % 360)
  return math.min(d, 360 - d)
end

describe('iris hue driven by the clock', function()
  it('is animated only when the clock is wired in', function()
    assert.is_true(graph.compile(n.hue({ shift = n.time({ speed = 90 }) })).animated)
    assert.is_false(graph.compile(n.hue({ shift = 90 })).animated)
  end)

  it('is deterministic for a given injected time', function()
    local wiring = recipes.rainbow({ speed = 1 })
    assert.equals(hsl_at(wiring, 0.37).h, hsl_at(wiring, 0.37).h)
  end)

  it('completes one rotation per second at speed 1, and two at speed 2', function()
    local one, two = recipes.rainbow({ speed = 1 }), recipes.rainbow({ speed = 2 })
    assert.is_true(apart(hsl_at(one, 0).h, hsl_at(one, 1).h) < 1)
    assert.is_true(apart(hsl_at(one, 0).h, hsl_at(one, 0.5).h) > 170)
    assert.is_true(apart(hsl_at(two, 0).h, hsl_at(two, 0.5).h) < 1)
  end)

  it('is continuous across the cycle boundary', function()
    -- The bug this guards: wrapping the clock puts a visible seam in the
    -- rotation once a cycle. `time` leaves it unbounded for exactly this.
    local wiring = recipes.rainbow({ speed = 1 })
    local before, after = hsl_at(wiring, 0.99).h, hsl_at(wiring, 1.01).h
    assert.is_true(apart(before, after) < 10)
  end)

  it('travels the hue while keeping lightness', function()
    local wiring = recipes.rainbow({ speed = 1 })
    local a, b = hsl_at(wiring, 0), hsl_at(wiring, 0.3)
    assert.is_true(apart(a.h, b.h) > 90)
    assert.is_true(math.abs(a.l - b.l) < 0.02)
  end)

  it('leaves greys grey, since they have no hue to travel', function()
    local grey = { r = 128, g = 128, b = 128 }
    local out = graph.run(graph.compile(recipes.rainbow({ speed = 1 })), ctx(0.4, grey)).at(1, 1)
    assert.are.same(grey, out)
  end)

  it('cycles a grey once given a saturation floor', function()
    local grey = { r = 128, g = 128, b = 128 }
    local wiring = recipes.rainbow({ speed = 1, min_saturation = 0.6 })
    local a = graph.run(graph.compile(wiring), ctx(0, grey)).at(1, 1)
    local b = graph.run(graph.compile(wiring), ctx(0.3, grey)).at(1, 1)
    assert.is_false(a.r == a.g and a.g == a.b)
    assert.is_false(a.r == b.r and a.g == b.g)
  end)

  it('holds still at speed 0', function()
    local wiring = recipes.rainbow({ speed = 0 })
    assert.is_false(graph.compile(wiring).animated)
    assert.equals(hsl_at(wiring, 0).h, hsl_at(wiring, 5).h)
  end)
end)

describe('iris pure colour transforms', function()
  it('scales brightness multiplicatively, so a dark colour never collapses', function()
    local out = graph.run(graph.compile(n.brightness({ factor = 0.5 })), ctx(0, { r = 20, g = 10, b = 4 })).at(1, 1)
    assert.are.same({ r = 10, g = 5, b = 2 }, out)
  end)

  it('pulls saturation toward the luma grey', function()
    local out = graph.run(graph.compile(n.saturation({ factor = 0 })), ctx(0)).at(1, 1)
    assert.equals(out.r, out.g)
    assert.equals(out.g, out.b)
  end)

  it('warms and cools with temperature', function()
    local warm =
      graph.run(graph.compile(n.temperature({ shift = 0.4 })), ctx(0, { r = 100, g = 100, b = 100 })).at(1, 1)
    local cool =
      graph.run(graph.compile(n.temperature({ shift = -0.4 })), ctx(0, { r = 100, g = 100, b = 100 })).at(1, 1)
    assert.is_true(warm.r > warm.b)
    assert.is_true(cool.b > cool.r)
  end)

  it('moves a colour a fraction of the way toward another', function()
    local out = graph
      .run(graph.compile(n.toward({ to = '#000000', amount = 0.5 })), ctx(0, { r = 200, g = 100, b = 50 }))
      .at(1, 1)
    assert.are.same({ r = 100, g = 50, b = 25 }, out)
  end)

  it('chains, each link seeing what the last one made', function()
    local chained = n.brightness({ factor = 0.5, color = n.saturation({ factor = 0 }) })
    local out = graph.run(graph.compile(chained), ctx(0, { r = 200, g = 100, b = 0 })).at(1, 1)
    assert.equals(out.r, out.g)
    assert.is_true(out.r < 100)
  end)
end)
