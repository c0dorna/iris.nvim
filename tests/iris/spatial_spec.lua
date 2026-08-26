local adapters = require('iris.adapters')
local compose = require('iris.engine.compose')
local state = require('iris.state')
local fx = require('iris.fx')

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

describe('iris.adapters.cells', function()
  before_each(function()
    vim.cmd('only')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local x = 1', 'print(x)', '', 'return x' })
    state.bump_generation()
  end)

  after_each(function()
    adapters.get('cells').clear(target_of('cells'))
  end)

  it('reports spatial capabilities', function()
    assert.same({ recolor = false, spatial = true }, adapters.get('cells').capabilities())
  end)

  it('gates effect kinds on adapter capabilities', function()
    assert.is_true(adapters.accepts('window', 'recolor'))
    assert.is_false(adapters.accepts('window', 'field'))
    assert.is_true(adapters.accepts('cells', 'field'))
    assert.is_true(adapters.accepts('cells', 'point'))
    assert.is_false(adapters.accepts('cells', 'recolor'))
  end)

  it('places extmarks for a field effect where text exists', function()
    local target = target_of('cells')
    adapters.get('cells').realize(target, layer_of({ fx.oceanic() }, target))

    local marks = vim.api.nvim_buf_get_extmarks(0, adapters.get('cells').namespace(), 0, -1, { details = true })
    assert.is_true(#marks > 0)
    assert.is_truthy(marks[1][4].hl_group)
  end)

  it('defines a bounded number of highlight groups, never one per cell', function()
    local target = target_of('cells')
    adapters.get('cells').realize(target, layer_of({ fx.oceanic() }, target))

    local groups = 0
    for name in pairs(vim.api.nvim_get_hl(0, {})) do
      if name:match('^IrisCell') then
        groups = groups + 1
      end
    end
    assert.is_true(groups > 0)
    assert.is_true(groups <= 2 * require('iris.config').options.quantize)
  end)

  it('paints nothing for a recolor-only layer', function()
    local target = target_of('cells')
    adapters.get('cells').realize(target, layer_of({ fx.brightness(0.5) }, target))
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapters.get('cells').namespace(), 0, -1, {}))
  end)

  it('stays sparse for a point-only layer', function()
    local target = target_of('cells')
    adapters.get('cells').realize(target, layer_of({ fx.galaxy({ density = 0.05 }) }, target))
    local marks = vim.api.nvim_buf_get_extmarks(0, adapters.get('cells').namespace(), 0, -1, {})
    assert.is_true(#marks < 40)
  end)

  it('replaces marks on repaint instead of stacking them', function()
    local target = target_of('cells')
    local adapter = adapters.get('cells')
    adapter.realize(target, layer_of({ fx.oceanic() }, target, 0))
    local first = #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {})
    adapter.realize(target, layer_of({ fx.oceanic() }, target, 500))
    assert.equals(first, #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {}))
  end)

  it('clear removes every mark', function()
    local target = target_of('cells')
    local adapter = adapters.get('cells')
    adapter.realize(target, layer_of({ fx.oceanic() }, target))
    adapter.clear(target)
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {}))
  end)
end)

describe('iris.adapters.void', function()
  before_each(function()
    vim.cmd('only')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'short', '', 'a bit longer line' })
    state.bump_generation()
  end)

  after_each(function()
    adapters.get('void').clear(target_of('void'))
  end)

  it('reports spatial capabilities', function()
    assert.same({ recolor = false, spatial = true }, adapters.get('void').capabilities())
  end)

  it('paints past end of line, including on empty lines', function()
    local target = target_of('void')
    adapters.get('void').realize(target, layer_of({ fx.oceanic() }, target))

    local marks = vim.api.nvim_buf_get_extmarks(0, adapters.get('void').namespace(), 0, -1, { details = true })
    assert.is_true(#marks > 0)

    local rows = {}
    for _, mark in ipairs(marks) do
      rows[mark[2]] = mark[4]
    end
    assert.is_truthy(rows[1], 'the empty second line should be painted')
    assert.is_truthy(rows[1].virt_text)
    assert.is_number(rows[1].virt_text_win_col)
  end)

  it('collapses contiguous columns into chunks rather than one per column', function()
    local target = target_of('void')
    adapters.get('void').realize(target, layer_of({ fx.oceanic() }, target))
    local marks = vim.api.nvim_buf_get_extmarks(0, adapters.get('void').namespace(), 0, -1, { details = true })
    for _, mark in ipairs(marks) do
      assert.is_true(#mark[4].virt_text < target.viewport.width)
    end
  end)

  it('ignores a point-only layer, since the void has no text to colour', function()
    local target = target_of('void')
    adapters.get('void').realize(target, layer_of({ fx.galaxy({ density = 1 }) }, target))
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapters.get('void').namespace(), 0, -1, {}))
  end)

  it('replaces marks on repaint and clears them on clear', function()
    local target = target_of('void')
    local adapter = adapters.get('void')
    adapter.realize(target, layer_of({ fx.oceanic() }, target, 0))
    local first = #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {})
    adapter.realize(target, layer_of({ fx.oceanic() }, target, 500))
    assert.equals(first, #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {}))
    adapter.clear(target)
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {}))
  end)
end)
