local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local iris = require('iris')
local fx = require('iris.fx')
local state = require('iris.state')
local adapters = require('iris.adapters')

---Counts highlight groups iris generated into the global namespace.
local function generated_groups()
  local n = 0
  for name, def in pairs(vim.api.nvim_get_hl(0, {})) do
    if vim.startswith(name, state.GENERATED_PREFIX) and next(def) ~= nil then
      n = n + 1
    end
  end
  return n
end

describe('iris reset', function()
  before_each(function()
    vim.cmd('only')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local x = 1', '', 'print(x)' })
    vim.api.nvim_set_hl(0, 'Normal', { fg = 0xffffff, bg = 0x1a1a1a })
    vim.api.nvim_set_hl(0, 'StatusLine', { fg = 0xffffff, bg = 0x333333 })
    vim.api.nvim_set_hl(0, 'Cursor', { bg = 0xffffff })
    state.bump_generation()
    iris.setup({ bindings = {} })
  end)

  after_each(function()
    iris.reset()
    require('iris.scheduler').stop()
  end)

  local function apply_everything()
    iris.apply('window', { support.scale(0.5) })
    iris.apply('cells', { support.point_effect() })
    iris.apply('void', { support.field_effect() })
    iris.apply('chrome', { support.scale(0.5) })
    iris.apply('cursor', { support.scale(0.5) })
  end

  -- The headline bug: adapters published highlight groups into the global
  -- namespace and never took them back, so after a colorscheme generation bump
  -- iris read its own output back as if it were the user's theme.
  it('leaves no generated highlight groups behind', function()
    apply_everything()
    assert.is_true(generated_groups() > 0)

    iris.reset()
    assert.equals(0, generated_groups())
  end)

  it('restores guicursor and the chrome groups', function()
    local before_cursor = vim.o.guicursor
    apply_everything()
    iris.reset()

    assert.equals(before_cursor, vim.o.guicursor)
    assert.equals(0xffffff, vim.api.nvim_get_hl(0, { name = 'StatusLine', link = false }).fg)
  end)

  it('unpaints every window and removes every extmark', function()
    vim.cmd('vsplit')
    apply_everything()
    iris.reset()

    for _, win in ipairs(vim.api.nvim_list_wins()) do
      assert.equals(0, vim.api.nvim_get_hl_ns({ winid = win }))
    end
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapters.get('cells').namespace(), 0, -1, {}))
    assert.equals(0, #vim.api.nvim_buf_get_extmarks(0, adapters.get('void').namespace(), 0, -1, {}))
  end)

  it('keeps iris output out of the base snapshot even after a generation bump', function()
    apply_everything()
    state.bump_generation()

    for name in pairs(state.hl_snapshot()) do
      assert.is_false(vim.startswith(name, state.GENERATED_PREFIX))
    end
  end)

  -- Stacking is a feature: combining effects is the point. What must hold is
  -- that unwinding the stack returns exactly to where it started.
  it('returns to the starting state however deep the stack got', function()
    local win = vim.api.nvim_get_current_win()
    for _ = 1, 6 do
      iris.apply('window', { support.scale(0.7), support.scale(0.8) })
    end
    assert.equals(6, #iris.applied())
    assert.is_true(vim.api.nvim_get_hl_ns({ winid = win }) > 0)

    iris.reset()
    assert.equals(0, #iris.applied())
    assert.equals(0, vim.api.nvim_get_hl_ns({ winid = win }))
    assert.equals(0, generated_groups())
  end)

  -- A binding disabled by a transient failure must come back. Without this a
  -- single bad frame silently kills it for the rest of the session.
  it('revives a binding that one bad frame disabled', function()
    local calls = 0
    iris.setup({
      bindings = {
        {
          when = 'always',
          target = 'window',
          effects = {
            fx.custom({
              kind = 'recolor',
              name = 'flaky',
              fn = function(sample)
                calls = calls + 1
                if calls == 1 then
                  error('one bad frame')
                end
                return sample.color
              end,
            }),
          },
        },
      },
    })
    iris.refresh()
    assert.is_true(require('iris.config').options.bindings[1].disabled)

    iris.reset()
    assert.is_nil(require('iris.config').options.bindings[1].disabled)
  end)

  -- A structurally impossible binding is a different case: reviving it every
  -- reset only to re-disable it on the same frame is correct, not a loop.
  it('re-disables a binding the target can never express', function()
    iris.setup({ bindings = { { when = 'always', target = 'cursor', effects = { support.field_effect() } } } })
    iris.refresh()
    iris.reset()
    assert.is_true(require('iris.config').options.bindings[1].disabled)
  end)
end)
