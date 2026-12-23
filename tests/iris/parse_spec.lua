local parse = require('iris.parse')

describe('iris.parse.call', function()
  it('reads a bare effect name', function()
    assert.same({ name = 'brightness' }, parse.call('brightness'))
  end)

  it('reads one positional number', function()
    local call = parse.call('brightness(0.3)')
    assert.equals('brightness', call.name)
    assert.equals(0.3, call.positional)
  end)

  it('reads named arguments', function()
    local call = parse.call('rainbow(speed=2, min_saturation=0.8)')
    assert.equals('rainbow', call.name)
    assert.same({ speed = 2, min_saturation = 0.8 }, call.named)
  end)

  it('reads a quoted and a bare hex string', function()
    assert.equals('#ff0000', parse.call("toward(color='#ff0000')").named.color)
    assert.equals('#ff0000', parse.call('toward(color=#ff0000)').named.color)
  end)

  it('rejects a second bare value, which would be ambiguous', function()
    assert.is_nil(parse.call('brightness(0.3, 0.4)'))
  end)

  it('rejects a non-numeric bare value and unreadable text', function()
    assert.is_nil(parse.call('brightness(abc)'))
    assert.is_nil(parse.call('!!'))
  end)
end)

describe('iris.parse.command', function()
  it('parses a target and one effect', function()
    local parsed = parse.command('window brightness(0.3)')
    assert.equals('window', parsed.target)
    assert.equals(1, #parsed.effects)
    assert.equals(0.3, parsed.effects[1].params.factor)
  end)

  -- The whole point of the grammar: a binding fits on one line, in the order
  -- it would be written in a config.
  it('parses several comma-separated effects', function()
    local parsed = parse.command('window brightness(0.3), saturation(0.4)')
    assert.equals(2, #parsed.effects)
    assert.equals('brightness', parsed.effects[1].name)
    assert.equals('saturation', parsed.effects[2].name)
  end)

  it('does not split on a comma inside an argument list', function()
    local parsed = parse.command('cursor rainbow(speed=2, min_saturation=0.8)')
    assert.equals(1, #parsed.effects)
    assert.equals(2, parsed.effects[1].params.speed)
    assert.equals(0.8, parsed.effects[1].params.min_saturation)
  end)

  it('accepts a bare effect and falls back to its default', function()
    local parsed = parse.command('background oceanic')
    assert.equals('background', parsed.target)
    assert.equals('oceanic', parsed.effects[1].name)
  end)

  it('surfaces a constructor error as a readable message', function()
    local parsed, err = parse.command('window rainbow(speed=-4)')
    assert.is_nil(parsed)
    assert.is_truthy(err:find('speed', 1, true))
  end)

  it('rejects an unknown effect and a missing target', function()
    assert.is_nil(parse.command('window plaid'))
    assert.is_nil(parse.command('window'))
  end)
end)

describe('iris.parse booleans', function()
  -- `transparent=false` is typed far more often than it is written in Lua, and
  -- a bare word would be rejected by the constructor as a non-boolean.
  it('reads true and false as booleans, not as words', function()
    assert.same({ name = 'galaxy', named = { transparent = false } }, parse.call('galaxy(transparent=false)'))
    assert.same({ name = 'galaxy', named = { transparent = true } }, parse.call('galaxy(transparent=true)'))
  end)

  it('builds an effect from a typed boolean', function()
    local parsed, err = parse.command('void galaxy(density=0.2, transparent=false)')
    assert.is_nil(err)
    assert.equals(false, parsed.effects[1].params.transparent)
  end)

  it('keeps a quoted true as the word', function()
    assert.same({ name = 'toward', named = { color = 'true' } }, parse.call("toward(color='true')"))
  end)
end)

describe('iris.parse.complete', function()
  it('offers every target and subcommand first', function()
    local out = parse.complete('Iris ')
    assert.is_true(vim.tbl_contains(out, 'window'))
    assert.is_true(vim.tbl_contains(out, 'background'))
    assert.is_true(vim.tbl_contains(out, 'group:airline'))
    assert.is_true(vim.tbl_contains(out, 'reset'))
  end)

  it('narrows to what has been typed', function()
    assert.same({ 'window' }, parse.complete('Iris w'))
    assert.is_true(vim.tbl_contains(parse.complete('Iris group:'), 'group:chrome'))
  end)

  it('offers effects once a target is given', function()
    assert.is_true(vim.tbl_contains(parse.complete('Iris window '), 'rainbow'))
    assert.same({ 'rainbow' }, parse.complete('Iris window rain'))
  end)

  -- Every parameter of an effect is reachable by Tab from inside its brackets,
  -- which is the only way to find them without reading the source.
  it('offers an effect parameters inside its brackets', function()
    local out = parse.complete('Iris window rainbow(')
    assert.is_true(vim.tbl_contains(out, 'rainbow(speed='))
    assert.is_true(vim.tbl_contains(out, 'rainbow(min_saturation='))
    assert.same({ 'rainbow(speed=' }, parse.complete('Iris window rainbow(sp'))
  end)

  -- A parameter after a comma and a space is its own word, with the bracket
  -- two words back, so the whole line decides the context.
  it('keeps offering parameters after a comma', function()
    local out = parse.complete('Iris window rainbow(speed=2, ')
    assert.is_true(vim.tbl_contains(out, 'strength='))
    assert.same({ 'strength=' }, parse.complete('Iris window rainbow(speed=2, stre'))
  end)

  it('offers the shared parameters of a position-driven effect', function()
    local out = parse.complete('Iris background oceanic(')
    for _, param in ipairs({ 'oceanic(blend=', 'oceanic(alpha=', 'oceanic(transparent=', 'oceanic(frequency=' }) do
      assert.is_true(vim.tbl_contains(out, param), param .. ' should be offered')
    end
  end)

  it('offers the values of a parameter that takes words', function()
    assert.is_true(vim.tbl_contains(parse.complete('Iris background oceanic(blend='), 'oceanic(blend=screen'))
    assert.same({ 'oceanic(blend=screen' }, parse.complete('Iris background oceanic(blend=sc'))
    assert.same(
      { 'galaxy(transparent=true', 'galaxy(transparent=false' },
      parse.complete('Iris void galaxy(transparent=')
    )
  end)

  it('goes back to effects once the brackets close', function()
    assert.same({ 'solar' }, parse.complete('Iris window rainbow(speed=2), sol'))
  end)

  it('reads a named group set as a target', function()
    local parsed, err = parse.command('group:airline brightness(0.5)')
    assert.is_nil(err)
    assert.equals('group:airline', parsed.target)
  end)
end)
