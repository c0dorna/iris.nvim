local compose = require('iris.engine.compose')
local fx = require('iris.fx')
local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')

local ctx = { time = 0, phase = 0, target = nil }

local base_groups = {
  Normal = { fg = 0xffffff },
  Comment = { fg = 0x808080, italic = true },
  ColorColumn = { bg = 0x333333 },
  Linked = { link = 'Normal' },
}

local function base(name)
  return base_groups[name] and vim.deepcopy(base_groups[name]) or nil
end

local function binding(effects)
  return { when = 'always', target = 'window', effects = effects }
end

describe('iris.engine.compose', function()
  -- The key names the namespace a window adapter paints. Two layers with
  -- different wirings sharing one would let an animated one repaint the colours
  -- of a window that another binding dims, every frame.
  it('keys layers of different wirings apart, even of the same node kind', function()
    local n = require('iris.node')
    local dim =
      compose.layer({ { when = 'always', target = 'window', graph = n.brightness({ factor = 0.5 }) } }, base, ctx)
    local glow =
      compose.layer({ { when = 'always', target = 'window', graph = n.brightness({ factor = 1.5 }) } }, base, ctx)
    assert.are_not.equal(dim.key, glow.key)
    local wiring = n.brightness({ factor = 0.5 })
    local again = { when = 'always', target = 'window', graph = wiring }
    assert.equals(compose.layer({ again }, base, ctx).key, compose.layer({ again }, base, ctx).key)
  end)

  it('transforms fg without inventing a bg', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    local def = layer:for_group('Normal')
    assert.equals(0x7f7f7f, def.fg)
    assert.is_nil(def.bg)
  end)

  it('transforms bg when present and preserves flags', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    assert.equals(0x191919, layer:for_group('ColorColumn').bg)
    assert.is_true(layer:for_group('Comment').italic)
  end)

  it('passes links through untouched', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    assert.same({ link = 'Normal' }, layer:for_group('Linked'))
  end)

  it('returns nil for unknown groups', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    assert.is_nil(layer:for_group('Nope'))
  end)

  it('chains effects in order across bindings', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }), binding({ support.scale(0.5) }) }, base, ctx)
    assert.equals(0x3f3f3f, layer:for_group('Normal').fg)
  end)

  it('answers at() with nil without spatial effects', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    assert.is_nil(layer:at(1, 1))
  end)

  it('derives a stable cache key from the effect specs', function()
    local a = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    local b = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    local c = compose.layer({ binding({ support.scale(0.6) }) }, base, ctx)
    assert.equals(a.key, b.key)
    assert.is_true(a.key ~= c.key)
  end)

  it('contains a throwing effect and records it once', function()
    local boom = {
      kind = 'recolor',
      name = 'boom',
      params = {},
      fn = function()
        error('kaput')
      end,
    }
    local layer = compose.layer({ binding({ boom, support.scale(0.5) }) }, base, ctx)
    assert.equals(0x7f7f7f, layer:for_group('Normal').fg)
    layer:for_group('Comment')
    assert.equals(1, #layer.errors)
    assert.equals('boom', layer.errors[1].effect)
  end)

  it('contains an effect returning garbage', function()
    local junk = {
      kind = 'recolor',
      name = 'junk',
      params = {},
      fn = function()
        return 'not a color'
      end,
    }
    local layer = compose.layer({ binding({ junk }) }, base, ctx)
    assert.equals(0xffffff, layer:for_group('Normal').fg)
    assert.equals(1, #layer.errors)
  end)

  it('reports whether the layer animates', function()
    assert.is_false(compose.layer({ binding({ support.scale(0.5) }) }, base, ctx).animated)
    assert.is_true(compose.layer({ binding({ support.animated() }) }, base, ctx).animated)
  end)

  local function spatial_target()
    return { kind = 'cells', win = 0, buf = 0, viewport = { topline = 1, botline = 24, width = 80, height = 24 } }
  end

  local function spatial_ctx()
    return { time = 0, phase = 0, target = spatial_target() }
  end

  it('has no spatial output without field or point effects', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }) }, base, ctx)
    assert.is_false(layer.spatial)
    assert.is_nil(layer:at(1, 1))
    assert.is_nil(layer:point_at(1, 1))
  end)

  ---Where a field has enough to say that it paints at all. The quiet parts
  ---come back nil now, which is what keeps them transparent.
  ---@param layer IrisLayer
  ---@return number row
  ---@return number col
  local function painted_cell(layer)
    for row = 1, 24 do
      for col = 1, 80 do
        if layer:at(row, col) ~= nil then
          return row, col
        end
      end
    end
    error('the field painted nothing anywhere')
  end

  it('answers at() from field effects and varies by position', function()
    local layer = compose.layer({ binding({ support.field_effect() }) }, base, spatial_ctx())
    assert.is_true(layer.spatial)

    local seen = {}
    for row = 1, 24 do
      for col = 1, 80 do
        local rgb = layer:at(row, col)
        if rgb ~= nil then
          seen[rgb.r .. ',' .. rgb.g .. ',' .. rgb.b] = true
        end
      end
    end
    assert.is_true(vim.tbl_count(seen) > 1)
    assert.is_nil(layer:point_at(1, 1))
  end)

  it('blends two field effects rather than chaining them', function()
    local one = compose.layer({ binding({ support.field_effect() }) }, base, spatial_ctx())
    local row, col = painted_cell(one)
    local solo = one:at(row, col)
    local blended = compose
      .layer({ binding({ support.field_effect(), support.field_effect({ blend = 'screen' }) }) }, base, spatial_ctx())
      :at(row, col)
    assert.is_true(blended.r >= solo.r and blended.g >= solo.g)
  end)

  -- A recolor effect consumes whatever is already there, so on a spatial
  -- target it transforms the surface instead of being turned away.
  it('answers recolor_at from recolor effects, from what is under the cell', function()
    local layer = compose.layer({ binding({ support.flat_effect() }) }, base, spatial_ctx())
    assert.is_true(layer.recolor)
    local rgb = layer:recolor_at(3, 7)
    assert.is_table(rgb)
    assert.is_true(require('iris.color').luma(rgb) < 200)
  end)

  -- A recolor effect is position-blind by contract, so running the chain once
  -- for a whole pane rather than once per cell is both correct and the
  -- difference between a comfortable frame and a tight one.
  it('runs a position-blind recolor chain once for a whole spatial target', function()
    local calls = 0
    local counted = fx.custom({
      kind = 'recolor',
      name = 'counted',
      fn = function(sample)
        calls = calls + 1
        return { r = sample.color.r, g = sample.color.g, b = 200 }
      end,
    })
    local layer = compose.layer({ binding({ counted }) }, base, spatial_ctx())
    for row = 1, 6 do
      for col = 1, 6 do
        layer:recolor_at(row, col)
      end
    end
    assert.equals(1, calls)
  end)

  -- One that does read position says so, and then it is asked about each cell.
  it('runs a positional recolor chain per cell when it says it reads position', function()
    local seen = {}
    local positional = fx.custom({
      kind = 'recolor',
      name = 'positional',
      positional = true,
      fn = function(sample)
        seen[sample.row .. ',' .. sample.col] = true
        return { r = sample.col, g = sample.row, b = 200 }
      end,
    })
    local layer = compose.layer({ binding({ positional }) }, base, spatial_ctx())
    for row = 1, 4 do
      for col = 1, 4 do
        layer:recolor_at(row, col)
      end
    end
    assert.equals(16, vim.tbl_count(seen))
    assert.is_not.same(layer:recolor_at(1, 1), layer:recolor_at(4, 4))
  end)

  -- Transparency stands in as black so an effect has something to work with.
  -- A chain that gives the black back unchanged has said nothing, and filling
  -- the cell with it would invent a background.
  it('declines a cell with nothing under it when the chain changes nothing', function()
    local layer = compose.layer({ binding({ support.scale(0.5) }) }, base, spatial_ctx())
    assert.is_true(layer:transparent_surface('bg'))
    assert.is_nil(layer:recolor_at(3, 7))
  end)

  it('answers point_at sparsely, leaving most cells nil', function()
    local layer = compose.layer({ binding({ support.point_effect() }) }, base, spatial_ctx())
    local painted = 0
    for row = 1, 24 do
      for col = 1, 80 do
        if layer:point_at(row, col) ~= nil then
          painted = painted + 1
        end
      end
    end
    assert.is_true(painted > 0 and painted < 80 * 24 * 0.2)
    assert.is_nil(layer:at(1, 1))
  end)

  it('contains a throwing field effect once instead of per cell', function()
    local boom = {
      kind = 'field',
      name = 'boomfield',
      params = {},
      blend = 'over',
      alpha = 1,
      fn = function()
        error('kaput')
      end,
    }
    local layer = compose.layer({ binding({ boom }) }, base, spatial_ctx())
    layer:at(1, 1)
    layer:at(2, 2)
    layer:at(3, 3)
    assert.equals(1, #layer.errors)
    assert.equals('boomfield', layer.errors[1].effect)
  end)

  it('memoizes per group', function()
    local calls = 0
    local counting = {
      kind = 'recolor',
      name = 'count',
      params = {},
      fn = function(sample)
        calls = calls + 1
        return sample.color
      end,
    }
    local layer = compose.layer({ binding({ counting }) }, base, ctx)
    layer:for_group('Normal')
    layer:for_group('Normal')
    assert.equals(1, calls)
  end)
end)
