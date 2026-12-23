local fx = require('iris.fx')
local color = require('iris.color')

local function sample(row, col)
  return { row = row, col = col, width = 80, height = 24 }
end

local function ctx(time)
  return { time = time, phase = 0, target = nil }
end

describe('iris.fx field effects', function()
  for _, name in ipairs({ 'solar', 'oceanic' }) do
    describe(name, function()
      it('is an animated field spec driven by speed', function()
        local spec = fx[name]()
        assert.equals('field', spec.kind)
        assert.equals(name, spec.name)
        assert.is_true(spec.animated)
        assert.equals('over', spec.blend)
        assert.equals(1, spec.alpha)
        assert.is_number(spec.params.speed)
      end)

      it('is static and not animated at speed 0', function()
        local spec = fx[name]({ speed = 0 })
        assert.is_false(spec.animated)
        assert.same(spec.fn(sample(7, 30), ctx(0)), spec.fn(sample(7, 30), ctx(9000)))
      end)

      it('is dense: never nil anywhere in the viewport', function()
        local spec = fx[name]()
        for row = 1, 24, 6 do
          for col = 1, 80, 20 do
            assert.is_table(spec.fn(sample(row, col), ctx(500)))
          end
        end
      end)

      it('is deterministic for a given injected time', function()
        local spec = fx[name]()
        assert.same(spec.fn(sample(5, 5), ctx(750)), spec.fn(sample(5, 5), ctx(750)))
      end)

      it('varies across space', function()
        local spec = fx[name]()
        local a = color.rgb_to_hex(spec.fn(sample(1, 1), ctx(0)))
        local b = color.rgb_to_hex(spec.fn(sample(20, 60), ctx(0)))
        assert.is_true(a ~= b)
      end)

      it('varies across time', function()
        local spec = fx[name]({ speed = 1 })
        local a = color.rgb_to_hex(spec.fn(sample(12, 40), ctx(0)))
        local b = color.rgb_to_hex(spec.fn(sample(12, 40), ctx(500)))
        assert.is_true(a ~= b)
      end)

      -- These scroll rather than loop. A looping field has a seam where it
      -- snaps back; scrolling has none, and speed makes the loop length
      -- meaningless anyway.
      it('keeps moving rather than returning to a start frame', function()
        local spec = fx[name]({ speed = 1 })
        assert.is_not.same(spec.fn(sample(7, 30), ctx(0)), spec.fn(sample(7, 30), ctx(1000)))
        assert.is_not.same(spec.fn(sample(7, 30), ctx(1000)), spec.fn(sample(7, 30), ctx(2000)))
      end)

      it('carries a declared blend mode and alpha through', function()
        local spec = fx[name]({ blend = 'screen', alpha = 0.4 })
        assert.equals('screen', spec.blend)
        assert.equals(0.4, spec.alpha)
      end)

      it('rejects a bad blend mode and a negative speed', function()
        assert.is_false((pcall(fx[name], { blend = 'plaid' })))
        assert.is_false((pcall(fx[name], { speed = -1 })))
      end)
    end)
  end

  -- The first build drew a single radial blob orbiting a fixed axis, which read
  -- as a ball rather than a field. What matters now is that brightness varies
  -- irregularly across the pane instead of falling off from one centre.
  it('solar varies irregularly across the pane rather than radially', function()
    local spec = fx.solar({ speed = 0 })
    local seen, samples = {}, 0
    for row = 1, 24, 3 do
      for col = 1, 80, 7 do
        seen[#seen + 1] = color.luma(spec.fn(sample(row, col), ctx(0)))
        samples = samples + 1
      end
    end

    local distinct = {}
    for _, v in ipairs(seen) do
      distinct[math.floor(v)] = true
    end
    assert.is_true(vim.tbl_count(distinct) > 3, 'field should not be one flat tone')

    -- A radial blob is monotonic along any ray from its centre. Noise is not.
    local reversals = 0
    for i = 3, #seen do
      local a, b, c = seen[i - 2], seen[i - 1], seen[i]
      if (b - a) * (c - b) < 0 then
        reversals = reversals + 1
      end
    end
    assert.is_true(reversals > samples / 8, 'field should change direction often, not fall off from one centre')
  end)

  it('oceanic wavefronts move across the pane over time', function()
    local spec = fx.oceanic({ speed = 1 })
    local moved = 0
    for col = 1, 80, 5 do
      if color.rgb_to_hex(spec.fn(sample(12, col), ctx(0))) ~= color.rgb_to_hex(spec.fn(sample(12, col), ctx(300))) then
        moved = moved + 1
      end
    end
    assert.is_true(moved > 8)
  end)
end)
