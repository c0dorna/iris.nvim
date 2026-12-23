local fx = require('iris.fx')
local color = require('iris.color')

---An opaque surface to lay the field over, so a cell that is painted at all
---comes back as a colour rather than as "nothing here".
local GROUND = { r = 0x20, g = 0x20, b = 0x28 }

local function sample(row, col, opts)
  return vim.tbl_extend('force', {
    row = row,
    col = col,
    width = 80,
    height = 24,
    color = GROUND,
    transparent = false,
  }, opts or {})
end

local function ctx(time)
  return { time = time, phase = 0, target = nil }
end

---Every colour a spec produces over a patch, skipping the cells it declines.
local function swatch(spec, time, opts)
  local out = {}
  for row = 1, 24 do
    for col = 1, 80 do
      local rgb = spec.fn(sample(row, col, opts), ctx(time))
      if rgb ~= nil then
        out[#out + 1] = color.rgb_to_hex(rgb)
      end
    end
  end
  return out
end

describe('iris.fx field effects', function()
  for _, name in ipairs({ 'solar', 'oceanic' }) do
    describe(name, function()
      it('is an animated field spec driven by speed', function()
        local spec = fx[name]()
        assert.equals('field', spec.kind)
        assert.equals(name, spec.name)
        assert.is_true(spec.animated)
        assert.equals('over', spec.blend)
        assert.equals(1, spec.alpha)
        assert.is_number(spec.params.speed)
      end)

      it('is static and not animated at speed 0', function()
        local spec = fx[name]({ speed = 0 })
        assert.is_false(spec.animated)
        assert.same(spec.fn(sample(7, 30), ctx(0)), spec.fn(sample(7, 30), ctx(9000)))
      end)

      -- A field used to paint every cell, which on a transparent pane meant a
      -- near-black wash everywhere it had nothing to say. Now it declines
      -- those cells, and an adapter leaves them as it found them.
      it('paints where it has something to contribute and declines the rest', function()
        local spec = fx[name]()
        local painted = #swatch(spec, 500)
        assert.is_true(painted > 0, 'should paint somewhere')
        assert.is_true(painted < 24 * 80, 'should leave the quiet parts alone')
      end)

      it('is deterministic for a given injected time', function()
        local spec = fx[name]()
        assert.same(spec.fn(sample(5, 5), ctx(750)), spec.fn(sample(5, 5), ctx(750)))
      end)

      it('varies across space', function()
        local spec = fx[name]()
        local seen = {}
        for _, hex in ipairs(swatch(spec, 0)) do
          seen[hex] = true
        end
        assert.is_true(vim.tbl_count(seen) > 4)
      end)

      it('varies across time', function()
        local spec = fx[name]({ speed = 1 })
        assert.is_not.same(swatch(spec, 0), swatch(spec, 500))
      end)

      -- These scroll rather than loop. A looping field has a seam where it
      -- snaps back; scrolling has none, and speed makes the loop length
      -- meaningless anyway.
      it('keeps moving rather than returning to a start frame', function()
        local spec = fx[name]({ speed = 1 })
        local a, b, c = swatch(spec, 0), swatch(spec, 1000), swatch(spec, 2000)
        assert.is_not.same(a, b)
        assert.is_not.same(b, c)
      end)

      -- The pattern used to be normalized to the window, so a pane that was
      -- thin on one axis squashed it. A cell's colour now depends only on
      -- where that cell is.
      it('renders a cell the same whatever shape the window is', function()
        local spec = fx[name]()
        assert.same(
          spec.fn(sample(9, 40, { width = 200, height = 60 }), ctx(400)),
          spec.fn(sample(9, 40, { width = 24, height = 5 }), ctx(400))
        )
      end)

      it('leaves cells with no colour of their own alone when told to', function()
        local spec = fx[name]({ transparent = false })
        assert.equals(0, #swatch(spec, 500, { color = { r = 0, g = 0, b = 0 }, transparent = true }))
        assert.is_true(#swatch(spec, 500) > 0)
      end)

      it('carries a declared blend mode and alpha through', function()
        local spec = fx[name]({ blend = 'screen', alpha = 0.4 })
        assert.equals('screen', spec.blend)
        assert.equals(0.4, spec.alpha)
      end)

      it('rejects a bad blend mode, a negative speed and a non-boolean gate', function()
        assert.is_false((pcall(fx[name], { blend = 'plaid' })))
        assert.is_false((pcall(fx[name], { speed = -1 })))
        assert.is_false((pcall(fx[name], { transparent = 'yes' })))
      end)
    end)
  end

  -- The first build drew a single radial blob orbiting a fixed axis, which read
  -- as a ball rather than a field. What matters now is that brightness varies
  -- irregularly across the pane instead of falling off from one centre.
  it('solar varies irregularly across the pane rather than radially', function()
    local spec = fx.solar({ speed = 0, intensity = 1 })
    local seen, samples = {}, 0
    for col = 1, 400, 4 do
      seen[#seen + 1] = color.luma(spec.fn(sample(9, col), ctx(0)) or GROUND)
      samples = samples + 1
    end

    local distinct = {}
    for _, v in ipairs(seen) do
      distinct[math.floor(v)] = true
    end
    assert.is_true(vim.tbl_count(distinct) > 3, 'field should not be one flat tone')

    -- A radial blob is monotonic along any ray from its centre. Noise is not.
    local reversals = 0
    for i = 3, #seen do
      local a, b, c = seen[i - 2], seen[i - 1], seen[i]
      if (b - a) * (c - b) < 0 then
        reversals = reversals + 1
      end
    end
    assert.is_true(reversals > samples / 12, 'field should change direction often, not fall off from one centre')
  end)

  it('oceanic wavefronts move across the pane over time', function()
    local spec = fx.oceanic({ speed = 1, intensity = 1 })
    local moved = 0
    for col = 1, 160, 2 do
      local a = spec.fn(sample(12, col), ctx(0))
      local b = spec.fn(sample(12, col), ctx(300))
      if a == nil or b == nil or color.rgb_to_hex(a) ~= color.rgb_to_hex(b) then
        moved = moved + 1
      end
    end
    assert.is_true(moved > 8)
  end)
end)
