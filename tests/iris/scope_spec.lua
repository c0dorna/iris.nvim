local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local compose = require('iris.engine.compose')

local base_groups = {
  Normal = { fg = 0xffffff, bg = 0x202020 },
  Comment = { fg = 0x808080 },
  MatchParen = { bg = 0x804020 },
  Visual = { bg = 0x303060 },
  ['@keyword'] = { fg = 0xcc6666 },
  ['@string'] = { fg = 0x66cc66 },
}

local function base(name)
  return base_groups[name] and vim.deepcopy(base_groups[name]) or nil
end

local function layer_of(binding)
  return compose.layer(
    { vim.tbl_extend('force', { when = 'always', target = 'window' }, binding) },
    base,
    { time = 0, phase = 0, target = nil }
  )
end

describe('iris binding scope', function()
  -- Without a scope a recolor effect transforms every channel of every group,
  -- which is why a rainbow on the text also cycles the matched bracket and the
  -- visual selection. Narrowing it is the whole point of the fields.
  it('transforms every channel of every group by default', function()
    local layer = layer_of({ effects = { support.scale(0.5) } })
    assert.equals(0x7f7f7f, layer:for_group('Normal').fg)
    assert.equals(0x101010, layer:for_group('Normal').bg)
    assert.equals(0x402010, layer:for_group('MatchParen').bg)
  end)

  it('limits an effect to the channels named', function()
    local layer = layer_of({ channels = { 'fg' }, effects = { support.scale(0.5) } })
    assert.equals(0x7f7f7f, layer:for_group('Normal').fg)
    assert.equals(0x202020, layer:for_group('Normal').bg, 'bg should be untouched')
    assert.equals(0x804020, layer:for_group('MatchParen').bg, 'a bg-only group should be untouched')
  end)

  it('limits an effect to the groups named', function()
    local layer = layer_of({ groups = { 'Normal', 'Comment' }, effects = { support.scale(0.5) } })
    assert.equals(0x7f7f7f, layer:for_group('Normal').fg)
    assert.equals(0x404040, layer:for_group('Comment').fg)
    assert.equals(0x303060, layer:for_group('Visual').bg, 'an unnamed group should be untouched')
  end)

  it('keeps an effect off the groups excepted', function()
    local layer = layer_of({ except = { 'MatchParen', 'Visual' }, effects = { support.scale(0.5) } })
    assert.equals(0x7f7f7f, layer:for_group('Normal').fg)
    assert.equals(0x804020, layer:for_group('MatchParen').bg)
    assert.equals(0x303060, layer:for_group('Visual').bg)
  end)

  -- A family is addressable without listing it, which matters for groups a
  -- plugin invents at runtime.
  it('matches a whole family by prefix', function()
    local layer = layer_of({ groups = { '@*' }, effects = { support.scale(0.5) } })
    assert.equals(0x663333, layer:for_group('@keyword').fg)
    assert.equals(0x336633, layer:for_group('@string').fg)
    assert.equals(0xffffff, layer:for_group('Normal').fg, 'a group outside the family should be untouched')
  end)

  it('combines groups and except, the exception winning', function()
    local layer = layer_of({ groups = { '@*' }, except = { '@string' }, effects = { support.scale(0.5) } })
    assert.equals(0x663333, layer:for_group('@keyword').fg)
    assert.equals(0x66cc66, layer:for_group('@string').fg)
  end)

  -- The window adapter keys a highlight namespace by the layer key, so two
  -- bindings that differ only in scope must not be handed the same namespace.
  it('keys the layer by the scope as well as the effects', function()
    local wide = layer_of({ effects = { support.scale(0.5) } })
    local narrow = layer_of({ channels = { 'fg' }, effects = { support.scale(0.5) } })
    assert.is_not.equals(wide.key, narrow.key)
  end)

  -- A spatial query knows its channel but has no group, so channel scoping
  -- still applies and group scoping cannot.
  it('applies channel scope to a spatial query', function()
    local target = { kind = 'cells', viewport = { width = 10, height = 4, topline = 1, botline = 4 } }
    local function spatial(binding)
      return compose.layer(
        { vim.tbl_extend('force', { when = 'always', target = 'cells' }, binding) },
        base,
        { time = 0, phase = 0, target = target }
      )
    end
    assert.is_table(spatial({ channels = { 'bg' }, effects = { support.scale(0.5) } }):recolor_at(1, 1, 'bg'))
    assert.is_nil(spatial({ channels = { 'fg' }, effects = { support.scale(0.5) } }):recolor_at(1, 1, 'bg'))
  end)
end)
