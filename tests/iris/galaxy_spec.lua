local fx = require('iris.fx')

local function ctx(time)
  return { time = time, phase = 0, target = nil }
end

local function paint_count(spec, time)
  local n = 0
  for row = 1, 24 do
    for col = 1, 80 do
      if spec.fn({ row = row, col = col, width = 80, height = 24 }, ctx(time)) ~= nil then
        n = n + 1
      end
    end
  end
  return n
end

describe('iris.fx.galaxy', function()
  it('is an animated point spec', function()
    local spec = fx.galaxy()
    assert.equals('point', spec.kind)
    assert.equals('galaxy', spec.name)
    assert.is_true(spec.animated)
  end)

  it('is sparse, painting a small fraction of the viewport', function()
    local n = paint_count(fx.galaxy({ density = 0.05 }), 0)
    assert.is_true(n > 0)
    assert.is_true(n < 80 * 24 * 0.2)
  end)

  it('scales the star count with density', function()
    assert.is_true(paint_count(fx.galaxy({ density = 0.2 }), 0) > paint_count(fx.galaxy({ density = 0.02 }), 0))
  end)

  it('keeps stars in place across frames, twinkling rather than teleporting', function()
    local spec = fx.galaxy({ density = 0.1, period = 1000 })
    local function star_set(time)
      local set = {}
      for row = 1, 24 do
        for col = 1, 80 do
          if spec.fn({ row = row, col = col, width = 80, height = 24 }, ctx(time)) ~= nil then
            set[row .. ',' .. col] = true
          end
        end
      end
      return set
    end
    assert.same(star_set(0), star_set(370))
  end)

  it('varies a star brightness over time', function()
    local spec = fx.galaxy({ density = 1, period = 1000 })
    local s = { row = 3, col = 9, width = 80, height = 24 }
    assert.is_true(require('iris.color').luma(spec.fn(s, ctx(0))) ~= require('iris.color').luma(spec.fn(s, ctx(400))))
  end)

  it('is deterministic for a given injected time', function()
    local spec = fx.galaxy({ density = 1 })
    local s = { row = 4, col = 4, width = 80, height = 24 }
    assert.same(spec.fn(s, ctx(250)), spec.fn(s, ctx(250)))
  end)

  it('rejects a density outside 0..1', function()
    assert.is_false((pcall(fx.galaxy, { density = 2 })))
  end)
end)
