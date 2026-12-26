local n = require('iris.node')
local graph = require('iris.engine.graph')
local recipes = require('iris.recipes')

---@param time number seconds
---@param width? number
---@param height? number
---@return table
local function ctx(time, width, height)
  width, height = width or 80, height or 24
  local rows = {}
  for i = 1, height do
    rows[i] = i
  end
  return {
    time = time,
    width = width,
    height = height,
    top = 1,
    bottom = height,
    rows = rows,
    probe = { color = { r = 30, g = 32, b = 40 }, transparent = false },
    under = function()
      return { r = 30, g = 32, b = 40 }
    end,
  }
end

---@param wiring IrisNode
---@param time number
---@return table painted, number count
local function run(wiring, time)
  local out = graph.run(graph.compile(wiring), ctx(time))
  local count = 0
  for row = 1, 24 do
    for col = 1, 80 do
      if out.at(row, col) ~= nil then
        count = count + 1
      end
    end
  end
  return out, count
end

describe('iris fields', function()
  it('is animated when driven by speed, and static without it', function()
    assert.is_true(graph.compile(recipes.oceanic({ speed = 0.4 })).animated)
    assert.is_false(graph.compile(recipes.oceanic({ speed = 0 })).animated)
    assert.is_true(graph.compile(recipes.solar({ speed = 0.4 })).animated)
    assert.is_false(graph.compile(recipes.solar({ speed = 0 })).animated)
  end)

  it('paints where it has something to contribute and declines the rest', function()
    -- The founding rule for a field: below the cutoff it paints nothing, so
    -- the quiet parts keep the theme's own background instead of a near-black
    -- wash.
    local _, count = run(recipes.oceanic({ intensity = 0.5 }), 0)
    assert.is_true(count > 0)
    assert.is_true(count < 24 * 80)
  end)

  it('declines everything when its intensity leaves nothing above the cutoff', function()
    local _, count = run(recipes.solar({ intensity = 0 }), 0)
    assert.equals(0, count)
  end)

  it('is deterministic for a given injected time', function()
    local wiring = recipes.oceanic({})
    local a = run(wiring, 0.63)
    local b = run(wiring, 0.63)
    assert.are.same(a.at(7, 31), b.at(7, 31))
  end)

  it('varies across space', function()
    local out = run(recipes.solar({ intensity = 1 }), 0)
    local seen = {}
    for col = 1, 80, 7 do
      local c = out.at(9, col)
      seen[c == nil and 'none' or (c.r .. ',' .. c.g)] = true
    end
    assert.is_true(vim.tbl_count(seen) > 2)
  end)

  it('varies across time, and keeps moving rather than returning to a start frame', function()
    local wiring = recipes.oceanic({ speed = 0.5 })
    local frames = {}
    for i = 0, 4 do
      local out = run(wiring, i * 0.7)
      local c = out.at(11, 40)
      frames[#frames + 1] = c == nil and 'none' or (c.r .. ',' .. c.g .. ',' .. c.b)
    end
    assert.is_true(vim.tbl_count(vim.fn.uniq(vim.deepcopy(frames))) > 1)
    assert.is_not.equal(frames[1], frames[#frames])
  end)

  it('renders a cell the same whatever shape the window is', function()
    -- A pattern normalized to the pane squashes when the pane is thin. These
    -- are sized in cells per 100 columns for exactly this reason.
    local compiled = graph.compile(recipes.oceanic({ speed = 0 }))
    local wide = graph.run(compiled, ctx(0, 200, 10)).at(5, 30)
    local narrow = graph.run(compiled, ctx(0, 40, 60)).at(5, 30)
    assert.are.same(wide, narrow)
  end)
end)

describe('iris field pieces', function()
  it('warps a wave so it bends rather than marching as clean stripes', function()
    local straight = n.colorize({ of = n.wave({ frequency = 3 }) })
    local bent = n.colorize({
      of = n.warp({ of = n.wave({ frequency = 3 }), by = n.noise({ scale = 3 }), amount = 12 }),
    })
    local a = graph.run(graph.compile(straight), ctx(0))
    local b = graph.run(graph.compile(bent), ctx(0))
    -- a straight wave gives the same colour down a column; a warped one does not
    assert.are.same(a.at(2, 20), a.at(18, 20))
    assert.is_not.same(b.at(2, 20), b.at(18, 20))
  end)

  it('narrows a field to its top with curve, which is what leaves gaps', function()
    local all = n.colorize({ of = n.noise({ scale = 3 }) })
    local tops = n.colorize({ of = n.curve({ of = n.noise({ scale = 3 }), from = 0.7 }) })
    local _, many = run(all, 0)
    local _, few = run(tops, 0)
    assert.is_true(few < many)
  end)

  it('combines two fields with math', function()
    local both = n.colorize({
      of = n.math({ a = n.wave({ axis = 'x', frequency = 3 }), b = n.wave({ axis = 'y', frequency = 2 }), op = 'mul' }),
    })
    assert.is_true(graph.compile(both).reads_position)
    local out = run(both, 0)
    assert.is_not.same(out.at(3, 10), out.at(3, 40))
  end)

  it('gives white noise no spatial structure, unlike fbm', function()
    -- Measured on the field itself: neighbouring cells of interpolated noise
    -- are close, and of white noise are not. That difference is the whole
    -- reason both kinds exist.
    local function roughness(kind)
      local node = n.noise({ kind = kind })
      local field = node.spec.eval(
        node,
        ctx(0),
        { kind = kind, scale = 4, octaves = 3, speed = 0, drift = 0, seed = 0, offset_x = 0, offset_y = 0 }
      )
      local total = 0
      for col = 1, 79 do
        total = total + math.abs(field.at(5, col) - field.at(5, col + 1))
      end
      return total / 79
    end
    assert.is_true(roughness('white') > roughness('fbm') * 3)
  end)
end)
