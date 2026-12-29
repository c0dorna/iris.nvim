local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local adapters = require('iris.adapters')
local compose = require('iris.engine.compose')
local config = require('iris.config')
local groups = require('iris.adapters.groups')
local iris = require('iris')
local state = require('iris.state')

local function layer_of(effects, kind)
  local target = state.window_targets()[1]
  target.kind = kind
  return compose.layer({ { when = 'always', target = kind, effects = effects } }, function(name)
    local snapshot = state.hl_snapshot()
    return snapshot[name] and vim.deepcopy(snapshot[name]) or nil
  end, { time = 0, phase = 0, target = target }),
    target
end

describe('iris named group sets', function()
  before_each(function()
    iris.reset()
    iris.setup({ fps = 0, bindings = {} })
    vim.api.nvim_set_hl(0, 'StatusLine', { fg = 0xffffff, bg = 0x404040 })
    vim.api.nvim_set_hl(0, 'airline_a', { fg = 0xffffff, bg = 0x806040 })
    vim.api.nvim_set_hl(0, 'airline_z', { fg = 0x202020, bg = 0x40ff80 })
    state.bump_generation()
  end)

  after_each(function()
    iris.reset()
  end)

  it('ships the sets nobody can look up', function()
    assert.is_table(config.options.groups.chrome)
    assert.is_table(config.options.groups.airline)
    assert.is_table(config.options.groups.lualine)
    assert.is_true(vim.tbl_contains(config.options.groups.chrome, 'StatusLine'))
  end)

  it('reads a key off a target name, and nothing off a plain one', function()
    assert.equals('airline', groups.key_of('group:airline'))
    assert.equals('my thing', groups.key_of('group:my thing'))
    assert.is_nil(groups.key_of('window'))
    assert.is_nil(groups.key_of('group'))
  end)

  it('resolves group:<key> to one adapter, whatever the key', function()
    assert.equals(groups, adapters.get('group:airline'))
    assert.equals(groups, adapters.get('group:anything-at-all'))
    assert.is_false((pcall(adapters.get, 'nonsense')))
  end)

  -- A set keeps working when a plugin publishes groups iris has never heard
  -- of, which is the whole reason a prefix entry exists.
  it('expands a prefix entry against what is actually loaded', function()
    local members = groups.members('airline')
    assert.is_true(vim.tbl_contains(members, 'airline_a'))
    assert.is_true(vim.tbl_contains(members, 'airline_z'))
    assert.is_false(vim.tbl_contains(members, 'StatusLine'))
  end)

  it('transforms a set and puts it back exactly as it was', function()
    local before = vim.api.nvim_get_hl(0, { name = 'airline_a', link = false })
    local layer, target = layer_of({ support.scale(0.5) }, 'group:airline')

    groups.realize(target, layer)
    local after = vim.api.nvim_get_hl(0, { name = 'airline_a', link = false })
    assert.is_not.equals(before.bg, after.bg)
    assert.equals(0x403020, after.bg)

    groups.clear(target)
    assert.same(before, vim.api.nvim_get_hl(0, { name = 'airline_a', link = false }))
  end)

  -- The set is written into the global namespace, which is also where it is
  -- read from. Transforming the live value compounds every frame and fades
  -- the group to black.
  it('never compounds, however many frames run', function()
    local layer, target = layer_of({ support.scale(0.5) }, 'group:airline')
    for _ = 1, 5 do
      groups.realize(target, layer)
    end
    assert.equals(0x403020, vim.api.nvim_get_hl(0, { name = 'airline_a', link = false }).bg)
  end)

  it('lets a user name a set of their own', function()
    iris.setup({
      fps = 0,
      groups = { mine = { 'StatusLine' } },
      bindings = { { when = 'always', target = 'group:mine', effects = { support.scale(0.5) } } },
    })
    assert.is_true(vim.tbl_contains(adapters.kinds(), 'group:mine'))
    assert.equals(0x202020, vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false }).bg)
  end)

  -- A set that stops matching has to be put back, which only happens if it is
  -- one of the kinds a refresh visits.
  it('restores a set once nothing targets it any more', function()
    local before = vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false })
    iris.setup({
      fps = 0,
      groups = { mine = { 'StatusLine' } },
      bindings = { { when = 'always', target = 'group:mine', effects = { support.scale(0.5) } } },
    })
    assert.is_not.same(before, vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false }))

    iris.setup({ fps = 0, groups = { mine = { 'StatusLine' } }, bindings = {} })
    assert.same(before, vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false }))
  end)

  -- A plugin may define its groups only once it is used, after iris already
  -- targets them, and as `default = true` so a colorscheme can take over.
  -- Writing an undefined group would define it empty, and that definition
  -- would then win over the plugin's own.
  it('leaves a group alone until something defines it', function()
    local layer, target = layer_of({ support.scale(0.5) }, 'group:late')
    config.options.groups.late = { 'IrisLateGroup' }
    groups.realize(target, layer)
    assert.same({}, vim.api.nvim_get_hl(0, { name = 'IrisLateGroup', link = false }))
    vim.api.nvim_set_hl(0, 'IrisLateGroup', { default = true, bg = 0x806040 })
    groups.realize(target, layer)
    assert.equals(0x403020, vim.api.nvim_get_hl(0, { name = 'IrisLateGroup', link = false }).bg)
    groups.clear(target)
    assert.equals(0x806040, vim.api.nvim_get_hl(0, { name = 'IrisLateGroup', link = false }).bg)
  end)

  -- `chrome_groups` named the one set that existed before sets were named.
  it('still accepts chrome_groups, as the chrome set', function()
    iris.setup({ fps = 0, chrome_groups = { 'airline_a' }, bindings = {} })
    assert.same({ 'airline_a' }, config.options.groups.chrome)
  end)
end)
