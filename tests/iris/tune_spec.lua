local tune = require('iris.tune')
local fx = require('iris.fx')

local meta = { min = 0, max = 2, step = 0.05 }

describe('iris.tune', function()
  describe('adjust', function()
    it('steps up and down with arrows', function()
      assert.equals(0.55, tune.adjust(0.5, meta, vim.keycode('<Right>')))
      assert.equals(0.45, tune.adjust(0.5, meta, vim.keycode('<Left>')))
      assert.equals(0.55, tune.adjust(0.5, meta, vim.keycode('<Up>')))
      assert.equals(0.45, tune.adjust(0.5, meta, vim.keycode('<Down>')))
    end)

    it('clamps at the meta bounds', function()
      assert.equals(2, tune.adjust(2, meta, vim.keycode('<Right>')))
      assert.equals(0, tune.adjust(0, meta, vim.keycode('<Left>')))
    end)

    it('accepts and cancels', function()
      assert.equals('accept', tune.adjust(0.5, meta, vim.keycode('<CR>')))
      assert.equals('cancel', tune.adjust(0.5, meta, vim.keycode('<Esc>')))
      assert.equals('cancel', tune.adjust(0.5, meta, 'q'))
    end)

    it('ignores unrelated keys', function()
      assert.equals(0.5, tune.adjust(0.5, meta, 'x'))
    end)
  end)

  describe('locate', function()
    it('finds the first binding carrying the effect', function()
      local bindings = {
        { when = 'always', target = 'window', effects = { fx.saturation(0.5) } },
        { when = 'unfocused', target = 'window', effects = { fx.brightness(0.5), fx.saturation(0.3) } },
      }
      local binding, index = tune.locate(bindings, 'brightness')
      assert.equals(bindings[2], binding)
      assert.equals(1, index)
    end)

    it('returns nil for an absent effect', function()
      assert.is_nil(tune.locate({}, 'brightness'))
    end)
  end)
end)
