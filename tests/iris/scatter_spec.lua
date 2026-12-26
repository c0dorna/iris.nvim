local n = require('iris.node')
local graph = require('iris.engine.graph')

---@param time number seconds
---@return table
local function ctx(time)
  local rows = {}
  for i = 1, 24 do
    rows[i] = i
  end
  return {
    time = time,
    width = 80,
    height = 24,
    top = 1,
    bottom = 24,
    rows = rows,
    probe = { color = { r = 30, g = 32, b = 40 }, transparent = false },
    under = function()
      return { r = 30, g = 32, b = 40 }
    end,
  }
end

---Calls a node's `eval` the way the graph would, lifting a plain number into
---the value shape a port that accepts a field hands over.
---@param node IrisNode
---@param time number
---@param args table
---@return table hits
local function hits(node, time, args)
  local lift = require('iris.nodes.value').lift
  local resolved = {}
  for key, v in pairs(args) do
    resolved[key] = (key == 'density' and type(v) == 'number') and lift(v) or v
  end
  return node.spec.eval(node, ctx(time), resolved)
end

---@param wiring IrisNode
---@param time number
---@return number
local function lit(wiring, time)
  local out = graph.run(graph.compile(wiring), ctx(time))
  local count = 0
  for row = 1, 24 do
    for col = 1, 80 do
      if out.at(row, col) ~= nil then
        count = count + 1
      end
    end
  end
  return count
end

describe('iris scatter', function()
  it('is animated unless its speed is zero', function()
    assert.is_true(graph.compile(n.colorize({ of = n.shape({ at = n.scatter({ speed = 0.5 }) }) })).animated)
    assert.is_false(graph.compile(n.colorize({ of = n.shape({ at = n.scatter({ speed = 0 }) }) })).animated)
  end)

  it('is sparse, lighting a small fraction of the region', function()
    local count = lit(n.colorize({ of = n.shape({ at = n.scatter({ density = 0.05 }), radius = 0 }) }), 0.3)
    assert.is_true(count > 0)
    assert.is_true(count < 24 * 80 * 0.2)
  end)

  it('scales the count with density', function()
    local few = #hits(n.scatter({}), 0.3, { density = 0.02, speed = 0.6, seed = 0 })
    local many = #hits(n.scatter({}), 0.3, { density = 0.25, speed = 0.6, seed = 0 })
    assert.is_true(many > few * 3)
  end)

  it('retires a hit and draws a new cell rather than holding the same one', function()
    -- The bug this guards: placement hashed from the cell alone leaves the
    -- same cells lit forever, breathing rather than being born and dying.
    local function cells(time)
      local seen = {}
      for _, hit in ipairs(hits(n.scatter({}), time, { density = 0.1, speed = 1, seed = 0 })) do
        seen[hit.row * 4096 + hit.col] = true
      end
      return seen
    end
    local early, late = cells(0.2), cells(4.2)
    local shared, total = 0, 0
    for key in pairs(early) do
      total = total + 1
      shared = shared + (late[key] and 1 or 0)
    end
    assert.is_true(total > 0)
    assert.is_true(shared < total * 0.5)
  end)

  it('does not light and extinguish the whole field together', function()
    -- every hit carries its own offset, so ages are spread across the field
    local ages = {}
    for _, hit in ipairs(hits(n.scatter({}), 0.4, { density = 0.2, speed = 0.6, seed = 0 })) do
      ages[#ages + 1] = hit.age
    end
    assert.is_true(#ages > 10)
    local low, high = false, false
    for _, age in ipairs(ages) do
      low = low or age < 0.3
      high = high or age > 0.7
    end
    assert.is_true(low and high)
  end)

  it('fades up from what was under the cell and back down to it', function()
    -- a spike envelope on fade: nothing at birth, most at the middle of a
    -- life, nothing again at the end
    local wiring = n.colorize({
      of = n.shape({ at = n.scatter({ density = 1, speed = 1 }), radius = 0, fade = n.envelope({ shape = 'spike' }) }),
      color = '#ffffff',
    })
    local compiled = graph.compile(wiring)
    local function brightness(time)
      local out = graph.run(compiled, ctx(time))
      local c = out.at(1, 1)
      return c == nil and 0 or c.r
    end
    local samples = {}
    for i = 0, 9 do
      samples[#samples + 1] = brightness(i / 10)
    end
    local lowest, highest = math.huge, -math.huge
    for _, v in ipairs(samples) do
      lowest = math.min(lowest, v)
      highest = math.max(highest, v)
    end
    assert.is_true(highest > lowest)
  end)

  it('is deterministic for a given injected time', function()
    local wiring = n.colorize({ of = n.shape({ at = n.scatter({ density = 0.1 }) }) })
    assert.equals(lit(wiring, 1.7), lit(wiring, 1.7))
  end)
end)

describe('iris shape', function()
  it('grows a hit into a run of cells, and a radius of zero into one', function()
    local at = n.threshold({ of = n.gradient({ axis = 'x' }), above = 0.9 })
    local wide = lit(n.colorize({ of = n.shape({ at = at, radius = 3 }) }), 0)
    local single = lit(n.colorize({ of = n.shape({ at = at, radius = 0 }) }), 0)
    assert.is_true(wide > single)
  end)

  it('draws a ring hollow and a dot solid', function()
    -- one hit, or neighbouring rings overlap and fill each other in
    local node = n.shape({})
    local one = { { row = 12, col = 40, age = 1, seed = 0, strength = 1 } }
    local function field(kind)
      return node.spec.eval(node, ctx(0), { at = one, kind = kind, radius = 6, fade = 1, thickness = 0.25 })
    end
    assert.is_true(field('dot').at(12, 40) > 0.9, 'a dot is brightest at its centre')
    assert.equals(0, field('ring').at(12, 40), 'a ring is hollow at its centre')
    assert.is_true(field('ring').at(12, 46) > 0, 'and lit at its edge')
  end)

  it('counts vertical distance double, since a cell is twice as tall as wide', function()
    -- one hit, placed by hand, so the extent can be measured rather than
    -- inferred from whatever a threshold happened to light
    local node = n.shape({})
    local one = { { row = 12, col = 40, age = 1, seed = 0, strength = 1 } }
    local field = node.spec.eval(node, ctx(0), { at = one, kind = 'dot', radius = 8, fade = 1, thickness = 0.9 })
    assert.is_true(field.at(12, 45) > 0, 'five columns away should be lit')
    assert.equals(0, field.at(17, 40), 'five rows away should not be, a cell being twice as tall')
  end)

  it('keeps a hit inside the region it was given', function()
    local node = n.shape({})
    local edge = { { row = 1, col = 1, age = 1, seed = 0, strength = 1 } }
    local field = node.spec.eval(node, ctx(0), { at = edge, kind = 'dot', radius = 9, fade = 1, thickness = 0.9 })
    assert.equals(0, field.at(0, 1), 'above the first row')
    assert.equals(0, field.at(1, 0), 'left of the first column')
    assert.equals(0, field.at(99, 1), 'below the last row')
  end)
end)
