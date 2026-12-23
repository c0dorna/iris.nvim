local quantize = require('iris.engine.quantize')

local viewport = { topline = 1, botline = 3, width = 4, height = 3 }

describe('iris.engine.quantize', function()
  it('returns empty tables for a recolor-only layer', function()
    local layer = {
      at = function()
        return nil
      end,
    }
    local out = quantize.palette(layer, viewport, 64)
    assert.same({}, out.colors)
    assert.same({}, out.cells)
  end)

  it('builds a bounded palette from a spatial layer', function()
    local layer = {
      at = function(_, row, col)
        return { r = (row * 40) % 256, g = (col * 40) % 256, b = 0 }
      end,
    }
    local out = quantize.palette(layer, viewport, 8)
    assert.is_true(#out.colors > 0)
    assert.is_true(#out.colors <= 8)
    assert.is_number(out.cells[1][1])
    assert.same(out.colors[out.cells[1][1]], require('iris.color').quantize({ r = 40, g = 40, b = 0 }, 8))
  end)

  it('reads the point query when asked for it', function()
    local layer = {
      at = function()
        return nil
      end,
      point_at = function(_, row)
        return row == 1 and { r = 90, g = 90, b = 90 } or nil
      end,
    }
    assert.same({}, quantize.palette(layer, viewport, 64).cells)
    local points = quantize.palette(layer, viewport, 64, 'point_at')
    assert.is_table(points.cells[1])
    assert.is_nil(points.cells[2])
  end)

  it('skips nil cells, keeping transparency', function()
    local layer = {
      at = function(_, row)
        return row == 2 and { r = 10, g = 10, b = 10 } or nil
      end,
    }
    local out = quantize.palette(layer, viewport, 64)
    assert.is_nil(out.cells[1])
    assert.is_table(out.cells[2])
  end)
end)
