local color = require('iris.color')

describe('iris.color', function()
  it('converts hex to rgb and back', function()
    assert.same({ r = 255, g = 128, b = 0 }, color.hex_to_rgb('#ff8000'))
    assert.equals('#ff8000', color.rgb_to_hex({ r = 255, g = 128, b = 0 }))
  end)

  it('converts nvim_get_hl integers to rgb and back', function()
    assert.same({ r = 0x12, g = 0x34, b = 0x56 }, color.num_to_rgb(0x123456))
    assert.equals(0x123456, color.rgb_to_num({ r = 0x12, g = 0x34, b = 0x56 }))
  end)

  -- Multiplicative 0.5 must reproduce these exact measured values.
  it('scales multiplicatively, matching the measured decision table', function()
    assert.equals('#7f7f7f', color.rgb_to_hex(color.scale(color.hex_to_rgb('#ffffff'), 0.5)))
    assert.equals('#404040', color.rgb_to_hex(color.scale(color.hex_to_rgb('#808080'), 0.5)))
    assert.equals('#191919', color.rgb_to_hex(color.scale(color.hex_to_rgb('#333333'), 0.5)))
  end)

  it('never clamps a dark colour to black at moderate factors', function()
    local dim = color.scale(color.hex_to_rgb('#202020'), 0.5)
    assert.is_true(dim.r > 0 and dim.g > 0 and dim.b > 0)
  end)

  it('clamps factors above one at channel ceiling', function()
    assert.same({ r = 255, g = 255, b = 255 }, color.scale({ r = 200, g = 200, b = 200 }, 2))
  end)

  it('desaturates toward the luma grey', function()
    local grey = color.saturate(color.hex_to_rgb('#ff0000'), 0)
    assert.equals(grey.r, grey.g)
    assert.equals(grey.g, grey.b)
    assert.same(color.hex_to_rgb('#ff0000'), color.saturate(color.hex_to_rgb('#ff0000'), 1))
  end)

  it('warms and cools through temperature', function()
    local warm = color.temperature({ r = 100, g = 100, b = 100 }, 1)
    assert.is_true(warm.r > 100 and warm.b < 100 and warm.g == 100)
    local cool = color.temperature({ r = 100, g = 100, b = 100 }, -1)
    assert.is_true(cool.r < 100 and cool.b > 100)
  end)

  it('quantizes into at most k distinct colours', function()
    local seen = {}
    for i = 0, 255 do
      seen[color.rgb_to_hex(color.quantize({ r = i, g = i, b = i }, 64))] = true
    end
    assert.is_true(vim.tbl_count(seen) <= 64)
  end)

  it('quantize is idempotent', function()
    local once = color.quantize({ r = 137, g = 42, b = 250 }, 64)
    assert.same(once, color.quantize(once, 64))
  end)

  it('round-trips rgb through hsl', function()
    for _, hex in ipairs({ '#ff0000', '#00ff00', '#0000ff', '#808080', '#123456', '#ffffff', '#000000' }) do
      local rgb = color.hex_to_rgb(hex)
      local back = color.hsl_to_rgb(color.rgb_to_hsl(rgb))
      assert.is_true(math.abs(back.r - rgb.r) <= 1)
      assert.is_true(math.abs(back.g - rgb.g) <= 1)
      assert.is_true(math.abs(back.b - rgb.b) <= 1)
    end
  end)

  it('reports greys as unsaturated', function()
    assert.equals(0, color.rgb_to_hsl({ r = 128, g = 128, b = 128 }).s)
  end)

  it('places primary hues where they belong', function()
    assert.equals(0, color.rgb_to_hsl(color.hex_to_rgb('#ff0000')).h)
    assert.equals(120, color.rgb_to_hsl(color.hex_to_rgb('#00ff00')).h)
    assert.equals(240, color.rgb_to_hsl(color.hex_to_rgb('#0000ff')).h)
  end)
end)
