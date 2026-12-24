local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local adapters = require('iris.adapters')
local compose = require('iris.engine.compose')
local state = require('iris.state')

local function target_of(kind)
  local target = state.window_targets()[1]
  target.kind = kind
  return target
end

local function layer_of(effects, target, time)
  return compose.layer({ { when = 'always', target = target.kind, effects = effects } }, function(name)
    local snapshot = state.hl_snapshot()
    return snapshot[name] and vim.deepcopy(snapshot[name]) or nil
  end, { time = time or 0, phase = 0, target = target })
end

describe('iris.adapters.chrome', function()
  before_each(function()
    vim.cmd('only')
    vim.api.nvim_set_hl(0, 'StatusLine', { fg = 0xffffff, bg = 0x333333 })
    vim.api.nvim_set_hl(0, 'TabLineFill', { fg = 0x808080 })
    state.bump_generation()
  end)

  after_each(function()
    adapters.get('chrome').clear(target_of('chrome'))
  end)

  it('expresses both recolor and spatial', function()
    assert.same({ recolor = true, spatial = true }, adapters.get('chrome').capabilities())
    assert.is_true(adapters.accepts('chrome', 'recolor'))
    assert.is_true(adapters.accepts('chrome', 'field'))
  end)

  it('recolours its chrome groups globally', function()
    local target = target_of('chrome')
    adapters.get('chrome').realize(target, layer_of({ support.scale(0.5) }, target))

    local sl = vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false })
    assert.equals(0x7f7f7f, sl.fg)
    assert.equals(0x191919, sl.bg)
  end)

  it('never invents a background on a chrome group that had none', function()
    local target = target_of('chrome')
    adapters.get('chrome').realize(target, layer_of({ support.scale(0.5) }, target))
    assert.is_nil(vim.api.nvim_get_hl(0, { name = 'TabLineFill', link = false }).bg)
  end)

  it('restores the original definitions on clear', function()
    local target = target_of('chrome')
    local adapter = adapters.get('chrome')
    adapter.realize(target, layer_of({ support.scale(0.5) }, target))
    adapter.clear(target)
    assert.equals(0xffffff, vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false }).fg)
  end)

  it('emits a segment string for a spatial layer', function()
    local target = target_of('chrome')
    local adapter = adapters.get('chrome')
    adapter.realize(target, layer_of({ support.field_effect() }, target))

    local segments = adapter.segments(target.win)
    assert.is_string(segments)
    assert.is_truthy(segments:find('%%#IrisChrome'))
    local groups = 0
    for name in pairs(vim.api.nvim_get_hl(0, {})) do
      if name:match('^IrisChrome') then
        groups = groups + 1
      end
    end
    assert.is_true(groups > 0 and groups <= require('iris.config').options.quantize)
  end)

  it('emits no segments for a recolor-only layer', function()
    local target = target_of('chrome')
    local adapter = adapters.get('chrome')
    adapter.realize(target, layer_of({ support.scale(0.5) }, target))
    assert.is_nil(adapter.segments(target.win))
  end)

  it('drops segments on clear', function()
    local target = target_of('chrome')
    local adapter = adapters.get('chrome')
    adapter.realize(target, layer_of({ support.field_effect() }, target))
    adapter.clear(target)
    assert.is_nil(adapter.segments(target.win))
  end)

  -- The one that matters most: chrome writes into the global namespace, so a
  -- naive implementation transforming whatever is currently set would compound
  -- every frame and fade the statusline to black.
  it('is idempotent: realizing twice equals realizing once', function()
    local target = target_of('chrome')
    local adapter = adapters.get('chrome')
    adapter.realize(target, layer_of({ support.scale(0.5) }, target))
    local once = vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false }).fg
    adapter.realize(target, layer_of({ support.scale(0.5) }, target))
    assert.equals(once, vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false }).fg)
  end)
end)
