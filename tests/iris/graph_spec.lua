local n = require('iris.node')
local graph = require('iris.engine.graph')
local recipes = require('iris.recipes')

---A region to evaluate against, with a known colour underneath.
---@param time number seconds
---@param under table|nil
---@return table
local function ctx(time, under)
  local rows = {}
  for i = 1, 24 do
    rows[i] = i
  end
  local probe = { color = under or { r = 40, g = 44, b = 52 }, transparent = false }
  return {
    time = time,
    width = 80,
    height = 24,
    top = 1,
    bottom = 24,
    rows = rows,
    probe = probe,
    under = function()
      return probe.color
    end,
  }
end

---@param result table
---@return number
local function painted(result)
  local count = 0
  for row = 1, 24 do
    for col = 1, 80 do
      if result.at(row, col) ~= nil then
        count = count + 1
      end
    end
  end
  return count
end

describe('iris.node', function()
  it('rejects an input port it does not have, naming the ones it does', function()
    local ok, err = pcall(n.noise, { scal = 4 })
    assert.is_false(ok)
    assert.matches('no input named `scal`', err.message)
    assert.matches('scale', err.message)
  end)

  it('accepts a number where a field is wanted, since a constant is a flat field', function()
    local ok = pcall(graph.compile, n.colorize({ of = 0.5, color = '#ffffff' }))
    assert.is_true(ok)
  end)

  it('refuses a field where only a number is wanted', function()
    -- `octaves` is one value for the whole frame; a per-cell one would quietly
    -- use whichever cell happened to be read first
    local ok, err = pcall(graph.compile, n.colorize({ of = n.noise({ octaves = n.noise({}) }) }))
    assert.is_false(ok)
    assert.matches('octaves', err.message)
  end)

  it('refuses a wiring that does not end in a colour', function()
    local ok, err = pcall(graph.compile, n.noise({}))
    assert.is_false(ok)
    assert.matches('end in a colour', err.message)
  end)

  it('reports a required input that was never wired', function()
    local ok, err = pcall(graph.compile, n.colorize({ color = '#ffffff' }))
    assert.is_false(ok)
    assert.matches('`of` is required', err.message)
  end)

  it('catches a wiring that loops back on itself', function()
    local loop = n.curve({ of = 0.5 })
    loop.args.of = loop
    local ok, err = pcall(graph.compile, n.colorize({ of = loop }))
    assert.is_false(ok)
    assert.matches('loops back', err.message)
  end)
end)

describe('iris.engine.graph', function()
  it('places a shared subgraph once, however many times it is used', function()
    local shared = n.noise({ scale = 4 })
    local compiled = graph.compile(n.colorize({ of = n.math({ a = shared, b = shared, op = 'mul' }) }))
    local names = {}
    for _, node in ipairs(compiled.order) do
      names[#names + 1] = node.spec.name
    end
    assert.are.same(1, #vim.tbl_filter(function(name)
      return name == 'noise'
    end, names))
  end)

  it('calls a graph animated when anything it reads is', function()
    assert.is_true(graph.compile(n.hue({ shift = n.time({}) })).animated)
    assert.is_false(graph.compile(n.hue({ shift = 40 })).animated)
  end)

  it('lets how many points burn at once be driven rather than set', function()
    -- density as a field is what makes a speckle breathe: almost empty,
    -- almost full, almost empty again, on a wave of zero frequency
    local breath = n.math({ a = n.wave({ frequency = 0, speed = 1 }), b = 0.9, op = 'mul' })
    local compiled = graph.compile(recipes.galaxy({ density = breath }))
    assert.is_true(compiled.animated)
    local function lit(time)
      local out = graph.run(compiled, ctx(time))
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
    -- a full turn of the wave: trough, crest, trough
    assert.is_true(lit(0.25) > lit(0.75) * 4)
  end)

  it('lets a node say it reads position only for some arguments', function()
    -- A wave of zero frequency is the same at every cell. Calling it
    -- positional routes a binding to a target with cells, where a `groups`
    -- scope has nothing to match against and is quietly lost: that is how a
    -- comment-only tint came out as a green pane.
    assert.is_false(graph.compile(n.toward({ to = '#5dffb1', amount = n.wave({ frequency = 0 }) })).reads_position)
    assert.is_true(graph.compile(n.toward({ to = '#5dffb1', amount = n.wave({ frequency = 2 }) })).reads_position)
  end)

  it('does not call a pure recolor chain position reading', function()
    -- `under` depends on what is on the cell, not on where the cell is.
    -- Marking it positional would route every recolor away from group targets.
    assert.is_false(graph.compile(n.brightness({ factor = 0.5 })).reads_position)
    assert.is_true(graph.compile(n.colorize({ of = n.noise({}) })).reads_position)
  end)

  it('reads what is under the cell through the probe, so one run serves many groups', function()
    local compiled = graph.compile(n.brightness({ factor = 0.5 }))
    local c = ctx(0)
    local result = graph.run(compiled, c)
    c.probe.color = { r = 200, g = 100, b = 50 }
    local a = result.at(1, 1)
    c.probe.color = { r = 100, g = 200, b = 20 }
    local b = result.at(1, 1)
    assert.are.same({ r = 100, g = 50, b = 25 }, a)
    assert.are.same({ r = 50, g = 100, b = 10 }, b)
  end)

  it('scales rather than offsetting, so a dark colour never collapses', function()
    local result = graph.run(graph.compile(n.brightness({ factor = 0.5 })), ctx(0, { r = 20, g = 10, b = 4 }))
    assert.are.same({ r = 10, g = 5, b = 2 }, result.at(1, 1))
  end)

  it('declines a cell below the cutoff instead of painting near-black over it', function()
    local result = graph.run(graph.compile(n.colorize({ of = 0, color = '#ffffff' })), ctx(0))
    assert.is_nil(result.at(1, 1))
  end)
end)

describe('iris node vocabulary', function()
  it('gives a shape at a point a run of lit cells around it, not one', function()
    local hits = n.threshold({ of = n.gradient({ axis = 'x', from = 0, to = 1 }), above = 0.95 })
    local wide = graph.run(graph.compile(n.colorize({ of = n.shape({ at = hits, radius = 3 }) })), ctx(0))
    local narrow = graph.run(graph.compile(n.colorize({ of = n.shape({ at = hits, radius = 0 }) })), ctx(0))
    assert.is_true(painted(wide) > painted(narrow))
  end)

  it('repeats each hit behind itself when looped, and never past its life', function()
    local once = n.scatter({ density = 0.3, speed = 0.5 })
    local many = n.loop({ of = once, times = 3, delay = 0.2, decay = 0.5 })
    local c = ctx(0.7)
    local a = #once.spec.eval(once, c, { density = require('iris.nodes.value').lift(0.3), speed = 0.5, seed = 0 })
    local hits = once.spec.eval(once, c, { density = require('iris.nodes.value').lift(0.3), speed = 0.5, seed = 0 })
    local b = #many.spec.eval(many, c, { of = hits, times = 3, delay = 0.2, decay = 0.55 })
    assert.is_true(b > a)
    for _, hit in ipairs(many.spec.eval(many, c, { of = hits, times = 3, delay = 0.2, decay = 0.55 })) do
      assert.is_true(hit.age >= 0 and hit.age <= 1)
    end
  end)

  it('moves a scattered hit to a different cell on its next life', function()
    -- The bug this guards: placement hashed from the cell alone leaves the
    -- same cells lit forever, breathing rather than being born and dying.
    local node = n.scatter({ density = 0.2, speed = 1 })
    local function cells_at(time)
      local seen = {}
      for _, hit in
        ipairs(
          node.spec.eval(node, ctx(time), { density = require('iris.nodes.value').lift(0.2), speed = 1, seed = 0 })
        )
      do
        seen[hit.row * 4096 + hit.col] = true
      end
      return seen
    end
    local early, late = cells_at(0.1), cells_at(3.1)
    local same, total = 0, 0
    for key in pairs(early) do
      total = total + 1
      if late[key] then
        same = same + 1
      end
    end
    assert.is_true(total > 0)
    assert.is_true(same < total)
  end)

  it('leaves a grey alone under a hue rotation unless told otherwise', function()
    local grey = { r = 128, g = 128, b = 128 }
    local plain = graph.run(graph.compile(n.hue({ shift = 120 })), ctx(0, grey)).at(1, 1)
    local forced = graph.run(graph.compile(n.hue({ shift = 120, min_saturation = 0.6 })), ctx(0, grey)).at(1, 1)
    assert.are.same(grey, plain)
    assert.is_false(forced.r == forced.g and forced.g == forced.b)
  end)

  it('leaves the clock unbounded, so a rotation has no seam', function()
    local node = n.time({ speed = 100 })
    assert.are.same(500, node.spec.eval(node, ctx(5), { speed = 100, wrap = 0 }).const)
    assert.are.same(140, node.spec.eval(node, ctx(5), { speed = 100, wrap = 360 }).const)
  end)
end)

describe('iris.recipes', function()
  it('rebuilds every look from the vocabulary, with nothing privileged', function()
    for _, name in ipairs(recipes.names()) do
      local ok, compiled = pcall(graph.compile, recipes[name]())
      assert.is_true(ok, name .. ' failed to compile')
      assert.is_true(#compiled.order > 1, name .. ' is not composed of anything')
    end
  end)

  it('paints something, and something different a moment later', function()
    -- `dim` does not move at all, and `smoke` moves with a binding's age
    -- rather than with the clock, so neither is judged by this. Both are
    -- covered where their own driver is: `lifetime_spec` for smoke.
    local time_driven = { dim = false, smoke = false }
    for _, name in ipairs(recipes.names()) do
      if time_driven[name] ~= false then
        local compiled = graph.compile(recipes[name]())
        local first = graph.run(compiled, ctx(0))
        local later = graph.run(compiled, ctx(1.3))
        assert.is_true(painted(first) > 0, name .. ' painted nothing')
        local differs = false
        for row = 1, 24 do
          for col = 1, 80 do
            local a, b = first.at(row, col), later.at(row, col)
            if (a == nil) ~= (b == nil) or (a ~= nil and b ~= nil and (a.r ~= b.r or a.g ~= b.g or a.b ~= b.b)) then
              differs = true
            end
          end
        end
        assert.is_true(differs, name .. ' does not move')
      end
    end
  end)

  it('lists a parameter set that matches what each recipe actually reads', function()
    -- `params` is written out for completion rather than derived, so this is
    -- what stops it drifting from the defaults inside each function.
    for _, name in ipairs(recipes.names()) do
      local listed = recipes.params[name]
      assert.is_not_nil(listed, name .. ' has no parameters listed')
      for _, key in ipairs(listed) do
        local tweaked = recipes[name]({ [key] = nil })
        assert.is_true(n.is(tweaked), name .. ' broke on ' .. key)
      end
      -- a name it does not take must not be listed
      local ok = pcall(recipes[name], { __nope = 1 })
      assert.is_true(ok, name .. ' rejected an unknown option, so params cannot be checked')
    end
  end)

  it('holds still when its speed is zero', function()
    assert.is_false(graph.compile(recipes.dim()).animated)
    assert.is_false(graph.compile(recipes.galaxy({ speed = 0 })).animated)
  end)
end)
