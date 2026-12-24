local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local airline = require('iris.integrations.airline')
local lualine = require('iris.integrations.lualine')
local compose = require('iris.engine.compose')

-- The base answers every name, because the integrations ask the layer to
-- transform colours that are not real highlight groups. That is why for_group
-- takes a base lookup rather than reading nvim_get_hl itself.
local function layer_of(effects)
  return compose.layer({ { when = 'always', target = 'chrome', effects = effects } }, function()
    return { fg = 0xffffff, bg = 0x333333 }
  end, { time = 0, phase = 0, target = nil })
end

describe('iris.integrations.airline', function()
  it('is inert when vim-airline is absent, never erroring', function()
    assert.is_false(airline.available())
    assert.has_no.errors(function()
      airline.apply()
      airline.restore()
    end)
  end)

  it('transforms gui colours in a palette', function()
    local palette = { normal = { airline_a = { '#ffffff', '#333333', '15', '236' } } }
    local out = airline.transform(palette, layer_of({ support.scale(0.5) }))

    assert.equals('#7f7f7f', out.normal.airline_a[1])
    assert.equals('#191919', out.normal.airline_a[2])
  end)

  it('leaves terminal slots and option strings alone', function()
    local palette = { normal = { airline_a = { '#ffffff', '#333333', '15', '236', 'bold' } } }
    local out = airline.transform(palette, layer_of({ support.scale(0.5) }))

    assert.equals('15', out.normal.airline_a[3])
    assert.equals('236', out.normal.airline_a[4])
    assert.equals('bold', out.normal.airline_a[5])
  end)

  it('passes through entries that are not colours', function()
    local palette = { accents = { red = { 'NONE', 'NONE', '', '' } } }
    local out = airline.transform(palette, layer_of({ support.scale(0.5) }))
    assert.equals('NONE', out.accents.red[1])
  end)

  it('does not mutate the palette it was given', function()
    local palette = { normal = { airline_a = { '#ffffff', '#333333', '15', '236' } } }
    airline.transform(palette, layer_of({ support.scale(0.5) }))
    assert.equals('#ffffff', palette.normal.airline_a[1])
  end)

  it('never compounds: transforming the same source twice is stable', function()
    local palette = { normal = { airline_a = { '#ffffff', '#333333', '15', '236' } } }
    local layer = layer_of({ support.scale(0.5) })
    assert.same(airline.transform(palette, layer), airline.transform(palette, layer))
  end)
end)

describe('iris.integrations.lualine', function()
  it('is inert when lualine is absent', function()
    assert.is_false(lualine.available())
    assert.has_no.errors(function()
      lualine.apply()
    end)
  end)

  it('transforms a lualine theme table', function()
    local theme = { normal = { a = { fg = '#ffffff', bg = '#333333', gui = 'bold' } } }
    local out = lualine.transform(theme, layer_of({ support.scale(0.5) }))

    assert.equals('#7f7f7f', out.normal.a.fg)
    assert.equals('#191919', out.normal.a.bg)
    assert.equals('bold', out.normal.a.gui)
  end)

  it('does not mutate the theme it was given', function()
    local theme = { normal = { a = { fg = '#ffffff', bg = '#333333' } } }
    lualine.transform(theme, layer_of({ support.scale(0.5) }))
    assert.equals('#ffffff', theme.normal.a.fg)
  end)
end)

describe('iris.chrome_layer', function()
  local iris = require('iris')

  after_each(function()
    iris.setup({})
    require('iris.scheduler').stop()
  end)

  it('is nil when nothing targets chrome, so an integration leaves the palette alone', function()
    iris.setup({})
    assert.is_nil(iris.chrome_layer())
  end)

  it('answers with a layer when a chrome binding matches', function()
    iris.setup({ bindings = { { when = 'always', target = 'chrome', effects = { support.scale(0.5) } } } })
    local layer = iris.chrome_layer()
    assert.is_table(layer)
    assert.is_function(layer.transform_color)
  end)

  it('is nil while iris is disabled', function()
    iris.setup({ bindings = { { when = 'always', target = 'chrome', effects = { support.scale(0.5) } } } })
    iris.disable()
    assert.is_nil(iris.chrome_layer())
    iris.enable()
  end)
end)
