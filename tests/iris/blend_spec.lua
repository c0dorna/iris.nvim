local color = require('iris.color')

local base = { r = 200, g = 100, b = 50 }
local top = { r = 50, g = 150, b = 200 }

describe('iris.color.blend', function()
  it('over replaces the base', function()
    assert.same(top, color.blend(base, top, 'over', 1))
  end)

  it('multiply darkens', function()
    local out = color.blend(base, top, 'multiply', 1)
    assert.equals(math.floor(200 * 50 / 255), out.r)
    assert.is_true(out.r < base.r)
  end)

  it('screen lightens', function()
    local out = color.blend(base, top, 'screen', 1)
    assert.is_true(out.r > base.r and out.g > base.g)
  end)

  it('add saturates at the ceiling', function()
    assert.equals(255, color.blend({ r = 200, g = 0, b = 0 }, { r = 200, g = 0, b = 0 }, 'add', 1).r)
  end)

  it('alpha zero is a no-op whatever the mode', function()
    for _, mode in ipairs({ 'over', 'multiply', 'screen', 'add' }) do
      assert.same(base, color.blend(base, top, mode, 0))
    end
  end)

  it('alpha interpolates toward the blended result', function()
    local half = color.blend(base, top, 'over', 0.5)
    assert.equals(color.clamp((base.r + top.r) / 2), half.r)
  end)

  it('falls back to over for an unknown mode, never throwing mid-frame', function()
    assert.same(top, color.blend(base, top, 'plaid', 1))
  end)
end)
