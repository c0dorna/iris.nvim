describe('iris.api', function()
  local iris

  before_each(function()
    package.loaded['iris'] = nil
    package.loaded['iris.api'] = nil
    package.loaded['iris.config'] = nil
    iris = require('iris')
    vim.cmd('only')
    vim.api.nvim_set_hl(0, 'Normal', { fg = 0xffffff })
    require('iris.state').bump_generation()
  end)

  after_each(function()
    iris.disable()
    require('iris.scheduler').stop()
  end)

  it('runs no timer for the static default binding', function()
    iris.setup({})
    iris.refresh()
    assert.is_false(require('iris.scheduler').running())
  end)

  it('starts and stops the timer with an animated binding', function()
    local fx = require('iris.fx')
    iris.setup({ bindings = { { when = 'always', target = 'window', effects = { fx.rainbow() } } } })
    iris.refresh()
    assert.is_true(require('iris.scheduler').running())

    iris.setup({})
    iris.refresh()
    assert.is_false(require('iris.scheduler').running())
  end)

  it('stops the timer on disable', function()
    local fx = require('iris.fx')
    iris.setup({ bindings = { { when = 'always', target = 'window', effects = { fx.rainbow() } } } })
    iris.refresh()
    iris.disable()
    assert.is_false(require('iris.scheduler').running())
  end)

  it('refresh is safe before setup was ever called', function()
    assert.has_no.errors(function()
      iris.refresh()
    end)
  end)

  it('refresh is idempotent', function()
    iris.setup({})
    iris.refresh()
    assert.has_no.errors(function()
      iris.refresh()
    end)
  end)

  it('dims the unfocused window with the default binding', function()
    iris.setup({})
    vim.cmd('vsplit')
    local focused = vim.api.nvim_get_current_win()
    iris.refresh()

    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local ns = vim.api.nvim_get_hl_ns({ winid = win })
      if win == focused then
        assert.equals(0, ns)
      else
        assert.is_true(ns > 0)
        local dimmed = vim.api.nvim_get_hl(ns, { name = 'Normal', link = false })
        assert.is_true(dimmed.fg < 0xffffff)
        assert.is_nil(dimmed.bg)
      end
    end
  end)

  it('keeps Normal background absent in both namespaces', function()
    iris.setup({})
    vim.cmd('vsplit')
    iris.refresh()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local ns = vim.api.nvim_get_hl_ns({ winid = win })
      local def = vim.api.nvim_get_hl(ns, { name = 'Normal', link = false })
      assert.is_nil(def.bg)
      assert.is_number(def.fg)
    end
  end)

  it('disable clears every window and toggle round-trips', function()
    iris.setup({})
    vim.cmd('vsplit')
    iris.refresh()
    iris.disable()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      assert.equals(0, vim.api.nvim_get_hl_ns({ winid = win }))
    end
    iris.toggle()
    assert.is_true(require('iris.config').options.enabled)
  end)

  it('disables a binding whose custom effect throws, once', function()
    local fx = require('iris.fx')
    iris.setup({
      bindings = {
        {
          when = 'always',
          target = 'window',
          effects = {
            fx.custom({
              kind = 'recolor',
              name = 'boom',
              fn = function()
                error('kaput')
              end,
            }),
          },
        },
      },
    })
    iris.refresh()
    assert.is_true(require('iris.config').options.bindings[1].disabled)
    assert.has_no.errors(function()
      iris.refresh()
    end)
  end)

  it('inspect reports matched bindings and resolved colours', function()
    iris.setup({})
    vim.cmd('vsplit')
    vim.cmd('wincmd p')
    local report = iris.inspect()
    assert.is_table(report)
    assert.is_table(report.matched)
  end)

  it('exposes condition combinators', function()
    assert.is_function(iris.when.all_of)
    assert.is_function(iris.when.any_of)
    assert.is_function(iris.when.not_)
  end)
end)
