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
      it('is an animated field spec', function()
        local spec = fx[name]()
        assert.equals('field', spec.kind)
        assert.equals(name, spec.name)
        assert.is_true(spec.animated)
        assert.equals('over', spec.blend)
        assert.equals(1, spec.alpha)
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
        local spec = fx[name]({ period = 1000 })
        local a = color.rgb_to_hex(spec.fn(sample(12, 40), ctx(0)))
        local b = color.rgb_to_hex(spec.fn(sample(12, 40), ctx(500)))
        assert.is_true(a ~= b)
      end)

      it('returns to its starting frame after a full period', function()
        local spec = fx[name]({ period = 1000 })
        assert.same(spec.fn(sample(7, 30), ctx(0)), spec.fn(sample(7, 30), ctx(1000)))
      end)

      it('carries a declared blend mode and alpha through', function()
        local spec = fx[name]({ blend = 'screen', alpha = 0.4 })
        assert.equals('screen', spec.blend)
        assert.equals(0.4, spec.alpha)
      end)

      it('rejects a bad blend mode and a non-positive period', function()
        assert.is_false((pcall(fx[name], { blend = 'plaid' })))
        assert.is_false((pcall(fx[name], { period = 0 })))
      end)
    end)
  end

  it('solar is brighter near its centre than at the far corner', function()
    local spec = fx.solar({ period = 1000, radius = 0.5 })
    -- At t=0 the centre sits at (0.8, 0.5) in normalized space.
    local near = color.luma(spec.fn({ row = 12, col = 64, width = 80, height = 24 }, ctx(0)))
    local far = color.luma(spec.fn({ row = 1, col = 1, width = 80, height = 24 }, ctx(0)))
    assert.is_true(near > far)
  end)
end)
