local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local adapters = require('iris.adapters')
local compose = require('iris.engine.compose')
local state = require('iris.state')

local function cursor_target()
  local target = state.window_targets()[1]
  target.kind = 'cursor'
  return target
end

local function layer_of(effects, target, time)
  return compose.layer({ { when = 'always', target = 'cursor', effects = effects } }, function(name)
    local snapshot = state.hl_snapshot()
    return snapshot[name] and vim.deepcopy(snapshot[name]) or nil
  end, { time = time or 0, phase = 0, target = target })
end

describe('iris.adapters.cursor', function()
  local saved_guicursor

  before_each(function()
    vim.cmd('only')
    saved_guicursor = vim.o.guicursor
    vim.api.nvim_set_hl(0, 'Cursor', { fg = 0x000000, bg = 0xffffff })
    state.bump_generation()
  end)

  after_each(function()
    adapters.get('cursor').clear(cursor_target())
    vim.o.guicursor = saved_guicursor
  end)

  it('is recolor-only, since a cursor has no position to vary across', function()
    assert.same({ recolor = true, spatial = false }, adapters.get('cursor').capabilities())
    assert.is_true(adapters.accepts('cursor', 'recolor'))
    assert.is_false(adapters.accepts('cursor', 'field'))
  end)

  it('defines IrisCursor from the transformed Cursor group', function()
    local target = cursor_target()
    adapters.get('cursor').realize(target, layer_of({ support.scale(0.5) }, target))

    local hl = vim.api.nvim_get_hl(0, { name = 'IrisCursor', link = false })
    local color = require('iris.color')
    assert.equals(
      color.rgb_to_num(color.quantize({ r = 0x7f, g = 0x7f, b = 0x7f }, require('iris.config').options.quantize)),
      hl.bg
    )
  end)

  -- Every write to a group `guicursor` points at makes Neovim tell the
  -- terminal about it again, and a terminal that blinks usually restarts the
  -- blink when it hears. An animated cursor wrote on every frame, which read
  -- as frantic flicker rather than as a pulse.
  it('writes the cursor group only when its colour actually changes', function()
    local target = cursor_target()
    local adapter = adapters.get('cursor')
    local writes = 0
    local real = vim.api.nvim_set_hl
    vim.api.nvim_set_hl = function(ns, name, def)
      if name == 'IrisCursor' then
        writes = writes + 1
      end
      return real(ns, name, def)
    end

    -- a colour that creeps: the point is that a frame which quantizes to the
    -- same colour as the last one must not be written again, because every
    -- write makes the terminal restart its cursor blink
    local effects = {
      support.effect('recolor', function(sample, ctx)
        local hsl = require('iris.color').rgb_to_hsl(sample.color)
        hsl.s = math.max(hsl.s, 0.9)
        hsl.h = hsl.h + (ctx.time or 0) * 0.02
        return require('iris.color').hsl_to_rgb(hsl)
      end, { name = 'creep', animated = true }),
    }
    for frame = 0, 20 do
      adapter.realize(target, layer_of(effects, target, frame * 16))
    end
    vim.api.nvim_set_hl = real

    assert.is_true(writes > 0, 'the cursor should be published at least once')
    assert.is_true(writes < 21, 'a frame that changes nothing should write nothing: ' .. writes)
  end)

  it('points guicursor at IrisCursor', function()
    local target = cursor_target()
    adapters.get('cursor').realize(target, layer_of({ support.scale(0.5) }, target))
    assert.is_truthy(vim.o.guicursor:find('IrisCursor', 1, true))
  end)

  it('restores guicursor on clear', function()
    local target = cursor_target()
    local adapter = adapters.get('cursor')
    local before = vim.o.guicursor
    adapter.realize(target, layer_of({ support.scale(0.5) }, target))
    adapter.clear(target)
    assert.equals(before, vim.o.guicursor)
  end)

  it('is idempotent, never compounding the transform', function()
    local target = cursor_target()
    local adapter = adapters.get('cursor')
    adapter.realize(target, layer_of({ support.scale(0.5) }, target))
    local once = vim.api.nvim_get_hl(0, { name = 'IrisCursor', link = false }).bg
    adapter.realize(target, layer_of({ support.scale(0.5) }, target))
    assert.equals(once, vim.api.nvim_get_hl(0, { name = 'IrisCursor', link = false }).bg)
  end)

  it('animates from injected time without touching a clock', function()
    local target = cursor_target()
    local adapter = adapters.get('cursor')
    vim.api.nvim_set_hl(0, 'Cursor', { bg = 0x3366cc })
    state.bump_generation()

    adapter.realize(target, layer_of({ support.animated() }, target, 0))
    local first = vim.api.nvim_get_hl(0, { name = 'IrisCursor', link = false }).bg
    adapter.realize(target, layer_of({ support.animated() }, target, 500))
    assert.is_true(vim.api.nvim_get_hl(0, { name = 'IrisCursor', link = false }).bg ~= first)
  end)

  it('preserves the shapes and blink timings the user configured', function()
    local target = cursor_target()
    vim.o.guicursor = 'n-v-c:block,i-ci-ve:ver25,r-cr-o:hor20,a:blinkwait700-blinkoff400-blinkon250'
    adapters.get('cursor').realize(target, layer_of({ support.scale(0.5) }, target))

    assert.is_truthy(vim.o.guicursor:find('block', 1, true))
    assert.is_truthy(vim.o.guicursor:find('ver25', 1, true))
    assert.is_truthy(vim.o.guicursor:find('hor20', 1, true))
    assert.is_truthy(vim.o.guicursor:find('blinkwait700', 1, true))
    assert.is_truthy(vim.o.guicursor:find('blinkon250', 1, true))
  end)

  it('subscribes ModeChanged from the target alone', function()
    local events = require('iris.const.events')
    local evs = events.for_bindings({ { when = 'always', target = 'cursor', effects = {} } })
    assert.is_true(vim.tbl_contains(evs, 'ModeChanged'))
  end)
end)
