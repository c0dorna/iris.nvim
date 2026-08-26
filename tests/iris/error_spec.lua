local error_module = require('iris.error')
local const = require('iris.const.error')

describe('iris.error', function()
  it('exposes the stable code enum from the spec', function()
    assert.same({
      UNKNOWN = 0,
      UNHANDLED = 1,
      IMPORT = 2,
      INVALID_CONFIG = 3,
      INVALID_EFFECT = 4,
      INVALID_TARGET = 5,
      INVALID_CONDITION = 6,
      ADAPTER_FAILED = 7,
      FRAME_OVERRUN = 8,
    }, const.code)
  end)

  describe('format', function()
    it('renders a string as itself', function()
      assert.same({ 'boom' }, error_module.format('boom'))
    end)

    it('renders an IrisError with its code', function()
      assert.same({ '[4] boom' }, error_module.format(error_module.new(const.code.INVALID_EFFECT, 'boom')))
    end)

    it('renders a message without a code', function()
      assert.same({ 'boom' }, error_module.format({ message = 'boom' }))
    end)

    it('flattens a list of errors into one line each', function()
      assert.same({ 'a', 'b' }, error_module.format({ 'a', 'b' }))
    end)

    it('renders arbitrary tables through vim.inspect without recursing forever', function()
      local t = {}
      t.self = t
      local lines = error_module.format(t)
      assert.equals(1, #lines)
    end)
  end)

  describe('unhandled', function()
    it('carries the UNHANDLED code and the location', function()
      local err = error_module.unhandled('iris.engine.compose')
      assert.equals(const.code.UNHANDLED, err.code)
      assert.is_truthy(err.message:find('iris.engine.compose', 1, true))
    end)
  end)
end)
