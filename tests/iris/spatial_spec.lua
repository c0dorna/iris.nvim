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

  it('takes every effect kind, since a target decides cells and not effects', function()
    assert.same({ recolor = true, spatial = true }, adapters.get('cells').capabilities())
    for _, kind in ipairs({ 'background', 'cells', 'void' }) do
      for _, effect_kind in ipairs({ 'recolor', 'field', 'point' }) do
        assert.is_true(adapters.accepts(kind, effect_kind), kind .. ' should accept ' .. effect_kind)
      end
    end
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

  -- A recolor effect consumes whatever is under the cell, so on a spatial
  -- target it transforms the surface rather than being refused.
  it('paints the recoloured surface for a recolor-only layer', function()
    local target = target_of('cells')
    vim.api.nvim_set_hl(0, 'Normal', { fg = 0xffffff, bg = 0x203040 })
    state.bump_generation()
    adapters.get('cells').realize(target, layer_of({ fx.toward({ hue = 120, amount = 1 }) }, target))
    assert.is_true(#vim.api.nvim_buf_get_extmarks(0, adapters.get('cells').namespace(), 0, -1, {}) > 0)
  end)

  -- Nothing under the cell means nothing to show. Painting the black that
  -- stood in for the absent colour would invent a background.
  it('leaves a transparent surface alone when the chain has nothing to say', function()
    local target = target_of('cells')
    vim.api.nvim_set_hl(0, 'Normal', { fg = 0xffffff })
    state.bump_generation()
    adapters.get('cells').realize(target, layer_of({ fx.brightness(0.5) }, target))
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapters.get('cells').namespace(), 0, -1, {}))
  end)

  it('stays sparse for a point-only layer', function()
    local target = target_of('cells')
    adapters.get('cells').realize(target, layer_of({ fx.galaxy({ density = 0.05 }) }, target))
    local marks = vim.api.nvim_buf_get_extmarks(0, adapters.get('cells').namespace(), 0, -1, {})
    assert.is_true(#marks < 40)
  end)

  -- The same frame twice must come out identical. A different frame may need a
  -- different number of marks, since a run of one colour collapses into one
  -- mark and the run layout moves with the wave. What must not happen is marks
  -- accumulating, so a bound is checked rather than exact equality.
  it('replaces marks on repaint instead of stacking them', function()
    local target = target_of('cells')
    local adapter = adapters.get('cells')
    local function marks()
      return #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {})
    end

    adapter.realize(target, layer_of({ fx.oceanic({ intensity = 1 }) }, target, 0))
    local first = marks()
    adapter.realize(target, layer_of({ fx.oceanic({ intensity = 1 }) }, target, 0))
    assert.equals(first, marks())

    adapter.realize(target, layer_of({ fx.oceanic({ intensity = 1 }) }, target, 500))
    assert.is_true(marks() <= target.viewport.height * target.viewport.width)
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

  it('takes every effect kind', function()
    assert.same({ recolor = true, spatial = true }, adapters.get('void').capabilities())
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

  -- Stars in empty space light individual cells. There is no text out there to
  -- colour, so a point is rendered as a lit cell over the terminal background
  -- rather than as a coloured glyph.
  it('lights individual cells for a point layer', function()
    local target = target_of('void')
    adapters.get('void').realize(target, layer_of({ fx.galaxy({ density = 1 }) }, target))
    assert.is_true(#vim.api.nvim_buf_get_extmarks(0, adapters.get('void').namespace(), 0, -1, {}) > 0)
  end)

  -- The cells a sparse effect declines must stay genuinely empty, not be
  -- filled with a background, or the void stops being transparent.
  it('leaves unlit cells untouched for a sparse point layer', function()
    local target = target_of('void')
    local adapter = adapters.get('void')
    adapter.realize(target, layer_of({ fx.galaxy({ density = 0.05 }) }, target))

    local painted = 0
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, { details = true })) do
      for _, chunk in ipairs(mark[4].virt_text or {}) do
        painted = painted + #chunk[1]
      end
    end
    assert.is_true(painted > 0)
    assert.is_true(painted < target.viewport.width * target.viewport.height * 0.25)
  end)

  it('replaces marks on repaint and clears them on clear', function()
    local target = target_of('void')
    local adapter = adapters.get('void')
    local function marks()
      return #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {})
    end

    -- The same frame twice must be identical. A different frame may legitimately
    -- need a different number of marks, since runs of one colour collapse into
    -- one mark and the run layout moves with the wave. What must not happen is
    -- marks accumulating, so the bound is checked rather than exact equality.
    adapter.realize(target, layer_of({ fx.oceanic() }, target, 0))
    local first = marks()
    adapter.realize(target, layer_of({ fx.oceanic() }, target, 0))
    assert.equals(first, marks())

    adapter.realize(target, layer_of({ fx.oceanic() }, target, 500))
    assert.is_true(marks() <= target.viewport.height * 4)

    adapter.clear(target)
    assert.equals(0, marks())
  end)
end)

describe('iris.adapters.background', function()
  before_each(function()
    vim.cmd('only')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'short', '', 'a bit longer line' })
    state.bump_generation()
  end)

  after_each(function()
    adapters.get('background').clear(target_of('background'))
  end)

  it('takes every effect kind', function()
    assert.same({ recolor = true, spatial = true }, adapters.get('background').capabilities())
  end)

  -- cells colours only where characters are and void only where they are not.
  -- A background is one surface, which is what this target exists to paint.
  it('covers both the text and the space past it', function()
    local target = target_of('background')
    adapters.get('background').realize(target, layer_of({ fx.oceanic() }, target))

    local marks = vim.api.nvim_buf_get_extmarks(0, adapters.get('background').namespace(), 0, -1, { details = true })
    local over_text, past_text = 0, 0
    for _, mark in ipairs(marks) do
      if mark[4].virt_text ~= nil then
        past_text = past_text + 1
      elseif mark[4].hl_group ~= nil then
        over_text = over_text + 1
      end
    end
    assert.is_true(over_text > 0, 'should paint behind the text')
    assert.is_true(past_text > 0, 'should paint past end of line')
  end)

  it('collapses runs rather than emitting one mark per column', function()
    local target = target_of('background')
    adapters.get('background').realize(target, layer_of({ fx.oceanic() }, target))
    local marks = vim.api.nvim_buf_get_extmarks(0, adapters.get('background').namespace(), 0, -1, {})
    assert.is_true(#marks < target.viewport.width)
  end)

  -- Stars on the background are the same stars as anywhere else: the target
  -- changes which cells they may land on, not whether they are allowed.
  it('lights points as well as fields', function()
    local target = target_of('background')
    local adapter = adapters.get('background')
    adapter.realize(target, layer_of({ fx.galaxy({ density = 1, speed = 0 }) }, target))
    assert.is_true(#vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {}) > 0)
  end)

  it('clears on clear', function()
    local target = target_of('background')
    local adapter = adapters.get('background')
    adapter.realize(target, layer_of({ fx.oceanic() }, target))
    adapter.clear(target)
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapter.namespace(), 0, -1, {}))
  end)
end)
