local config = require('iris.config')

describe('iris.config', function()
  after_each(function()
    config.setup()
  end)

  it('starts from the defaults', function()
    local options = config.setup()

    assert.is_true(options.enabled)
    assert.equals(30, options.fps)
    assert.equals(64, options.quantize)
    assert.is_true(options.pause_on_focus_lost)
    assert.is_nil(options.unfocused_fps)
  end)

  -- iris recolours the whole editor. Shipping a binding would mean installing
  -- the plugin changes how Neovim looks before the user has asked for anything.
  it('ships no bindings at all', function()
    assert.same({}, config.setup().bindings)
  end)

  it('discards previous options on setup', function()
    config.setup({ fps = 60 })
    assert.equals(30, config.setup({}).fps)
  end)

  it('keeps previous options on extend', function()
    config.setup({ fps = 60 })
    local options = config.extend({ quantize = 32 })

    assert.equals(60, options.fps)
    assert.equals(32, options.quantize)
  end)

  -- The generalized wholesale-replacement rule. tbl_deep_extend merges arrays
  -- index by index, so a shorter user list would inherit the tail of the default.
  it('replaces list-valued fields wholesale instead of merging index by index', function()
    local options = config.setup({
      bindings = { { when = 'always', target = 'window', effects = {} } },
    })

    assert.equals(1, #options.bindings)
    assert.equals('always', options.bindings[1].when)
  end)

  it('replaces nested lists wholesale too', function()
    config.setup()
    local one_effect = {
      kind = 'recolor',
      name = 'custom',
      params = {},
      fn = function(sample)
        return sample.color
      end,
    }
    local options = config.extend({
      bindings = { { when = 'focused', target = 'window', effects = { one_effect } } },
    })

    assert.equals(1, #options.bindings)
    assert.equals(1, #options.bindings[1].effects)
    assert.equals('custom', options.bindings[1].effects[1].name)
  end)

  it('does not let a caller mutate the defaults', function()
    local options = config.setup()
    options.fps = 999
    table.insert(options.bindings, { when = 'always', target = 'window', effects = {} })

    local fresh = config.defaults()
    assert.equals(30, fresh.fps)
    assert.equals(0, #fresh.bindings)
  end)

  it('has live options at require time, before any setup call', function()
    package.loaded['iris.config'] = nil
    local fresh = require('iris.config')
    assert.is_table(fresh.options)
    assert.is_table(fresh.options.bindings)
  end)
end)
