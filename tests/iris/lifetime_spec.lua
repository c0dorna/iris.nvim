local n = require('iris.node')
local graph = require('iris.engine.graph')
local recipes = require('iris.recipes')
local resolve = require('iris.engine.resolve')

---@param focused boolean
---@return IrisTargetState
local function state(focused)
  return { focused = focused, mode = focused and 'i' or 'n', filetype = 'lua', floating = false }
end

---Resolves one binding at a moment, returning whether it is live and how far
---through its life it is.
---@param binding table
---@param memory table
---@param now number
---@param holds boolean
---@return boolean live
---@return number|nil age
local function tick(binding, memory, now, holds)
  local ages = {}
  local matched = resolve.resolve({ binding }, state(holds), { now = now, memory = memory, ages = ages })
  return #matched > 0, ages[binding]
end

describe('iris binding lifetimes', function()
  it('runs for its time and then stops, while the condition still holds', function()
    -- The point of `once`: a burst fires rather than holds. Without this a
    -- mode-change effect would sit there for as long as the mode did.
    local binding, memory = { when = 'focused', once = 1.0, target = 'window' }, {}
    assert.is_true((tick(binding, memory, 0, true)))
    assert.is_true((tick(binding, memory, 500, true)))
    assert.is_false((tick(binding, memory, 1000, true)))
    assert.is_false((tick(binding, memory, 5000, true)))
  end)

  it('reports how far through it is, so an effect can shape itself', function()
    local binding, memory = { when = 'focused', once = 2.0, target = 'window' }, {}
    local _, start = tick(binding, memory, 1000, true)
    local _, middle = tick(binding, memory, 2000, true)
    local _, late = tick(binding, memory, 2800, true)
    assert.equals(0, start)
    assert.is_true(math.abs(middle - 0.5) < 0.01)
    assert.is_true(math.abs(late - 0.9) < 0.01)
  end)

  it('re-arms on the next rising edge, not on the condition staying true', function()
    local binding, memory = { when = 'focused', once = 1.0, target = 'window' }, {}
    assert.is_true((tick(binding, memory, 0, true)))
    assert.is_false((tick(binding, memory, 1500, true)), 'spent')
    assert.is_false((tick(binding, memory, 1600, false)), 'condition dropped')
    local live, age = tick(binding, memory, 1700, true)
    assert.is_true(live, 'fires again on the next rise')
    assert.equals(0, age)
  end)

  it('leaves a binding without a lifetime exactly as it was', function()
    local binding, memory = { when = 'focused', target = 'window' }, {}
    assert.is_true((tick(binding, memory, 0, true)))
    assert.is_true((tick(binding, memory, 99999, true)))
    assert.is_false((tick(binding, memory, 99999, false)))
    assert.same({}, memory)
  end)

  it('judges a one-shot on its condition alone when given no clock', function()
    -- `resolve` is called without a clock by `inspect` and by specs; a
    -- one-shot that silently never matched there would be a trap.
    local binding = { when = 'focused', once = 1.0, target = 'window' }
    assert.equals(1, #resolve.resolve({ binding }, state(true)))
    assert.equals(0, #resolve.resolve({ binding }, state(false)))
  end)
end)

describe('iris since', function()
  ---@param age number
  ---@return table
  local function ctx(age)
    local rows = {}
    for i = 1, 24 do
      rows[i] = i
    end
    return {
      time = 0,
      width = 80,
      height = 24,
      top = 1,
      bottom = 24,
      rows = rows,
      age = age,
      probe = { color = { r = 30, g = 32, b = 40 }, transparent = false },
      under = function()
        return { r = 30, g = 32, b = 40 }
      end,
    }
  end

  it('is the binding age, and maps onto a range', function()
    local plain, scaled = n.since({}), n.since({ to = 4 })
    assert.equals(0.25, plain.spec.eval(plain, ctx(0.25), { from = 0, to = 1 }).const)
    assert.equals(1, scaled.spec.eval(scaled, ctx(0.25), { from = 0, to = 4 }).const)
  end)

  it('keeps the timer running, since a burst is only asked for mid-flight', function()
    assert.is_true(graph.compile(recipes.smoke()).animated)
  end)

  it('reads zero for a binding with no lifetime, rather than failing', function()
    local node = n.since({})
    assert.equals(0, node.spec.eval(node, ctx(nil), { from = 0, to = 1 }).const)
  end)
end)

describe('iris.recipes.smoke', function()
  ---@param age number
  ---@return number covered, number mean
  local function burn(age)
    local rows = {}
    for i = 1, 24 do
      rows[i] = i
    end
    local out = graph.run(graph.compile(recipes.smoke()), {
      time = 0,
      width = 80,
      height = 24,
      top = 1,
      bottom = 24,
      rows = rows,
      age = age,
      probe = { color = { r = 30, g = 32, b = 40 }, transparent = false },
      under = function()
        return { r = 30, g = 32, b = 40 }
      end,
    })
    local covered, total = 0, 0
    for row = 1, 24 do
      for col = 1, 80 do
        local c = out.at(row, col)
        if c ~= nil then
          covered = covered + 1
          total = total + c.r
        end
      end
    end
    return covered, covered > 0 and total / covered or 0
  end

  it('is nothing at either end of its life and most in the middle', function()
    local born = burn(0)
    local peak = burn(0.5)
    local gone = burn(1)
    assert.equals(0, born)
    assert.equals(0, gone)
    assert.is_true(peak > 80 * 24 * 0.5, 'should cover most of the pane at its peak')
  end)

  it('climbs: the same cell is not the same at two ages', function()
    local _, early = burn(0.3)
    local _, late = burn(0.7)
    assert.is_not.equal(early, late)
  end)
end)
