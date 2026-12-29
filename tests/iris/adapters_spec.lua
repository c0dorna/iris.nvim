local adapters = require('iris.adapters')
local compose = require('iris.engine.compose')
local state = require('iris.state')
local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local const = require('iris.const.error')

local ctx = { time = 0, phase = 0, target = nil }

local function fresh_layer()
  return compose.layer({ { when = 'always', target = 'window', effects = { support.scale(0.5) } } }, function(name)
    local snapshot = state.hl_snapshot()
    return snapshot[name] and vim.deepcopy(snapshot[name]) or nil
  end, ctx)
end

describe('iris.adapters', function()
  before_each(function()
    vim.cmd('only')
    vim.api.nvim_set_hl(0, 'Normal', { fg = 0xffffff })
    vim.api.nvim_set_hl(0, 'ColorColumn', { bg = 0x333333 })
    state.bump_generation()
  end)

  it('rejects unknown target kinds with INVALID_TARGET', function()
    local ok, err = pcall(adapters.get, 'hologram')
    assert.is_false(ok)
    assert.equals(const.code.INVALID_TARGET, err.code)
  end)

  it('reports window capabilities as recolor-only', function()
    assert.same({ recolor = true, spatial = false }, adapters.get('window').capabilities())
  end)

  describe('window', function()
    it('realizes a dimmed namespace onto the window', function()
      local win = vim.api.nvim_get_current_win()
      local target = state.window_targets()[1]
      local layer = fresh_layer()

      adapters.get('window').realize(target, layer)

      local ns = vim.api.nvim_get_hl_ns({ winid = win })
      assert.is_true(ns > 0)
      local dimmed = vim.api.nvim_get_hl(ns, { name = 'Normal', link = false })
      assert.equals(0x7f7f7f, dimmed.fg)
    end)

    -- An empty NormalNC in a window's namespace is not "nothing": Neovim takes
    -- it over the namespace's Normal for the window without the focus, which
    -- then draws its text in the global colours, undimmed.
    it('writes no group that has nothing to write', function()
      vim.api.nvim_set_hl(0, 'NormalNC', {})
      state.bump_generation()
      local target = state.window_targets()[1]
      adapters.get('window').realize(target, fresh_layer())
      local ns = vim.api.nvim_get_hl_ns({ winid = target.win })
      assert.is_nil(vim.api.nvim_get_hl(ns, {}).NormalNC)
      assert.equals(0x7f7f7f, vim.api.nvim_get_hl(ns, { name = 'Normal', link = false }).fg)
    end)

    it('halves an existing background but never invents one', function()
      local target = state.window_targets()[1]
      adapters.get('window').realize(target, fresh_layer())
      local ns = vim.api.nvim_get_hl_ns({ winid = target.win })

      local cc = vim.api.nvim_get_hl(ns, { name = 'ColorColumn', link = false })
      assert.equals(0x191919, cc.bg)
      local normal = vim.api.nvim_get_hl(ns, { name = 'Normal', link = false })
      assert.is_nil(normal.bg)
    end)

    it('clear restores the default namespace', function()
      local target = state.window_targets()[1]
      local adapter = adapters.get('window')
      adapter.realize(target, fresh_layer())
      adapter.clear(target)
      assert.equals(0, vim.api.nvim_get_hl_ns({ winid = target.win }))
    end)

    it('repaints an animated layer in place instead of allocating a namespace', function()
      -- Needs a chromatic base: rainbow travels hue, and the white Normal from
      -- before_each is a grey with no hue, so it would correctly not move.
      vim.api.nvim_set_hl(0, 'Normal', { fg = 0x3366cc })
      state.bump_generation()

      local fx_rainbow = support.animated()
      local target = state.window_targets()[1]
      local adapter = adapters.get('window')

      local function animated_layer(time)
        return compose.layer({ { when = 'always', target = 'window', effects = { fx_rainbow } } }, function(name)
          local snapshot = state.hl_snapshot()
          return snapshot[name] and vim.deepcopy(snapshot[name]) or nil
        end, { time = time, phase = 0, target = target })
      end

      adapter.realize(target, animated_layer(0))
      local ns = vim.api.nvim_get_hl_ns({ winid = target.win })
      local first = vim.api.nvim_get_hl(ns, { name = 'Normal', link = false }).fg

      adapter.realize(target, animated_layer(500))
      assert.equals(ns, vim.api.nvim_get_hl_ns({ winid = target.win }))
      assert.is_true(vim.api.nvim_get_hl(ns, { name = 'Normal', link = false }).fg ~= first)
    end)

    it('reuses the namespace for an identical layer key', function()
      local target = state.window_targets()[1]
      local adapter = adapters.get('window')
      adapter.realize(target, fresh_layer())
      local first = vim.api.nvim_get_hl_ns({ winid = target.win })
      adapter.realize(target, fresh_layer())
      assert.equals(first, vim.api.nvim_get_hl_ns({ winid = target.win }))
    end)
  end)

  describe('state', function()
    it('builds structured targets for every window', function()
      vim.cmd('vsplit')
      local targets = state.window_targets()
      assert.equals(2, #targets)
      for _, t in ipairs(targets) do
        assert.equals('window', t.kind)
        assert.is_number(t.win)
        assert.is_number(t.buf)
        assert.is_number(t.viewport.width)
        assert.is_number(t.viewport.topline)
      end
    end)

    it('marks only the current window focused', function()
      vim.cmd('vsplit')
      local current = vim.api.nvim_get_current_win()
      for _, t in ipairs(state.window_targets()) do
        assert.equals(t.win == current, state.target_state(t).focused)
      end
    end)

    it('unfocuses everything when the editor loses focus', function()
      state.editor_focused = false
      local t = state.window_targets()[1]
      assert.is_false(state.target_state(t).focused)
      state.editor_focused = true
    end)
  end)
end)
