local compose = require('iris.engine.compose')
local fx = require('iris.fx')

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
  it('transforms fg without inventing a bg', function()
    local layer = compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx)
    local def = layer:for_group('Normal')
    assert.equals(0x7f7f7f, def.fg)
    assert.is_nil(def.bg)
  end)

  it('transforms bg when present and preserves flags', function()
    local layer = compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx)
    assert.equals(0x191919, layer:for_group('ColorColumn').bg)
    assert.is_true(layer:for_group('Comment').italic)
  end)

  it('passes links through untouched', function()
    local layer = compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx)
    assert.same({ link = 'Normal' }, layer:for_group('Linked'))
  end)

  it('returns nil for unknown groups', function()
    local layer = compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx)
    assert.is_nil(layer:for_group('Nope'))
  end)

  it('chains effects in order across bindings', function()
    local layer = compose.layer({ binding({ fx.brightness(0.5) }), binding({ fx.brightness(0.5) }) }, base, ctx)
    assert.equals(0x3f3f3f, layer:for_group('Normal').fg)
  end)

  it('answers at() with nil without spatial effects', function()
    local layer = compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx)
    assert.is_nil(layer:at(1, 1))
  end)

  it('derives a stable cache key from the effect specs', function()
    local a = compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx)
    local b = compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx)
    local c = compose.layer({ binding({ fx.brightness(0.6) }) }, base, ctx)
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
    local layer = compose.layer({ binding({ boom, fx.brightness(0.5) }) }, base, ctx)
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
    assert.is_false(compose.layer({ binding({ fx.brightness(0.5) }) }, base, ctx).animated)
    assert.is_true(compose.layer({ binding({ fx.rainbow() }) }, base, ctx).animated)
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
