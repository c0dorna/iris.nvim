local adapters = require('iris.adapters')
local support = dofile(vim.fn.getcwd() .. '/tests/support.lua')
local iris = require('iris')
local quantize = require('iris.engine.quantize')
local state = require('iris.state')

local function lines(n)
  local out = {}
  for i = 1, n do
    out[i] = ('line %d with some text on it'):format(i)
  end
  return out
end

local function painted_rows(ns, buf)
  local rows = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf or 0, ns, 0, -1, {})) do
    rows[mark[2] + 1] = true
  end
  return rows
end

describe('iris.engine.quantize', function()
  local color = require('iris.color')

  -- The palette inlines the quantizing that `color.quantize` spells out,
  -- because calling it per cell cost a pow, a closure and a table 5,520 times
  -- a frame. Inlining it is only safe while the two agree exactly.
  it('snaps a colour exactly as color.quantize does', function()
    local region = { topline = 1, botline = 1, lines = { 1 }, width = 9, height = 1 }
    for _, k in ipairs({ 8, 27, 64, 216 }) do
      local wanted, got = {}, {}
      local layer = {
        answers = { at = true },
        at = function(_, _, col)
          local rgb = { r = col * 28 - 20, g = 255 - col * 31, b = col * col }
          wanted[#wanted + 1] = color.quantize(rgb, k)
          return rgb
        end,
      }
      local palette = quantize.palette(layer, region, k, 'at', 'bg')
      for col = 1, region.width do
        got[#got + 1] = palette.colors[palette.cells[1][col]]
      end
      assert.same(wanted, got, 'disagreed at k = ' .. k)
    end
  end)

  it('skips a query the layer cannot answer, instead of walking every cell', function()
    local asked = 0
    local layer = {
      answers = { at = false },
      at = function()
        asked = asked + 1
        return { r = 1, g = 2, b = 3 }
      end,
    }
    local out = quantize.palette(layer, { topline = 1, botline = 40, width = 200, height = 40 }, 64, 'at', 'bg')
    assert.equals(0, asked)
    assert.same({}, out.colors)
  end)

  it('still walks when a layer does not say what it answers', function()
    local asked = 0
    local layer = {
      at = function()
        asked = asked + 1
        return nil
      end,
    }
    quantize.palette(layer, { topline = 1, botline = 2, lines = { 1, 2 }, width = 3, height = 2 }, 64, 'at', 'bg')
    assert.equals(6, asked)
  end)
end)

describe('iris spatial coverage', function()
  before_each(function()
    iris.reset()
    iris.setup({ fps = 0, bindings = {} })
    vim.cmd('silent! only')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines(400))
    vim.api.nvim_set_hl(0, 'Normal', { fg = 0xffffff, bg = 0x202028 })
    state.bump_generation()
  end)

  after_each(function()
    iris.reset()
    vim.cmd('silent! only')
  end)

  -- Extmarks belong to the buffer, so two panes on one buffer share them. The
  -- region painted has to be both panes' together, or one of them shows the
  -- effect stopping partway down.
  it('covers every pane showing the buffer, not just one of them', function()
    local buf = vim.api.nvim_get_current_buf()
    vim.cmd('split')
    local top, bottom = unpack(vim.api.nvim_list_wins())

    vim.api.nvim_win_call(top, function()
      vim.cmd('normal! gg')
    end)
    vim.api.nvim_win_call(bottom, function()
      vim.cmd('normal! 200G')
    end)
    vim.cmd('redraw')

    local covered = {}
    for _, target in ipairs(state.window_targets()) do
      if target.buf == buf then
        for _, line in ipairs(target.viewport.lines) do
          covered[line] = true
        end
      end
    end

    local coverage = state.window_targets()[1].coverage
    for line in pairs(covered) do
      assert.is_true(vim.tbl_contains(coverage.lines, line), 'line ' .. line .. ' should be covered')
    end

    iris.apply({ target = 'background', graph = support.wash() })
    local rows = painted_rows(adapters.get('background').namespace(), buf)
    local hits = 0
    for line in pairs(covered) do
      if rows[line] then
        hits = hits + 1
      end
    end
    assert.is_true(hits > 0, 'something should be painted inside the covered lines')
  end)

  -- Two panes scrolled far apart show two thin bands, not everything between
  -- them. Painting the span would be thousands of lines of work a frame.
  it('covers the lines panes show, never the gap between them', function()
    vim.cmd('split')
    local top, bottom = unpack(vim.api.nvim_list_wins())
    vim.api.nvim_win_call(top, function()
      vim.cmd('normal! gg')
    end)
    vim.api.nvim_win_call(bottom, function()
      vim.cmd('normal! 380G')
    end)
    vim.cmd('redraw')

    local coverage = state.window_targets()[1].coverage
    assert.is_true(#coverage.lines < 100, 'two small panes should not cover hundreds of lines')
    assert.is_true(coverage.botline - coverage.topline > #coverage.lines, 'the gap should not be covered')
  end)

  -- A closed fold hides any number of lines between the first and the last
  -- line a window shows. Treating that range as the work to do is how a frame
  -- turns into a hang.
  it('counts the lines a window shows, not the range they span', function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines(4000))
    vim.wo.foldmethod = 'manual'
    vim.cmd('redraw')
    vim.cmd('2,3990fold')
    vim.cmd('redraw')

    local viewport = state.window_targets()[1].viewport
    assert.is_true(#viewport.lines <= viewport.height, 'never more lines than the window is tall')
    assert.is_true(viewport.botline - viewport.topline > #viewport.lines, 'the fold should not be walked line by line')
    assert.same(viewport.lines, quantize.rows(viewport))
  end)

  -- A synthetic region, such as the one row a statusline is, has no line list,
  -- so its height is what bounds it.
  it('bounds a region with no line list by its height', function()
    assert.same({ 1 }, quantize.rows({ topline = 1, botline = 9000, width = 10, height = 1 }))
    assert.equals(3, #quantize.rows({ topline = 5, botline = 9000, width = 10, height = 3 }))
  end)

  -- A field bound to `window` has nowhere to go in a highlight namespace, so
  -- it paints the pane that window shows instead of being refused.
  it('sends a position-driven effect bound to window to the pane it names', function()
    -- a wiring that genuinely reads position; a flat wash does not, and is
    -- correctly treated as a recolor rather than routed away
    iris.apply({ target = 'window', graph = support.ramp() })
    assert.is_true(#vim.api.nvim_buf_get_extmarks(0, adapters.get('background').namespace(), 0, -1, {}) > 0)
  end)
end)
