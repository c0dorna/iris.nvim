local fx = require('iris.fx')
local color = require('iris.color')

local GROUND = { r = 0, g = 0, b = 0 }

local function ctx(time)
  return { time = time, phase = 0, target = nil }
end

local function cell(row, col, opts)
  return vim.tbl_extend(
    'force',
    { row = row, col = col, width = 80, height = 24, color = GROUND, transparent = false },
    opts or {}
  )
end

---Which cells hold a star at this instant.
local function star_set(spec, time, opts)
  local set, n = {}, 0
  for row = 1, 24 do
    for col = 1, 80 do
      if spec.fn(cell(row, col, opts), ctx(time)) ~= nil then
        set[row .. ',' .. col] = true
        n = n + 1
      end
    end
  end
  return set, n
end

describe('iris.fx.galaxy', function()
  it('is an animated point spec', function()
    local spec = fx.galaxy()
    assert.equals('point', spec.kind)
    assert.equals('galaxy', spec.name)
    assert.is_true(spec.animated)
  end)

  it('is sparse, painting a small fraction of the viewport', function()
    local _, n = star_set(fx.galaxy({ density = 0.05 }), 0)
    assert.is_true(n > 0)
    assert.is_true(n < 80 * 24 * 0.2)
  end)

  it('scales the star count with density', function()
    local _, many = star_set(fx.galaxy({ density = 0.2 }), 0)
    local _, few = star_set(fx.galaxy({ density = 0.02 }), 0)
    assert.is_true(many > few)
  end)

  -- A star is born somewhere, fades up, fades down, and goes out, and another
  -- cell is drawn next. The first build hashed placement from the cell alone,
  -- so the same cells held the same stars for the whole session and nothing
  -- ever moved.
  it('retires stars and draws new cells instead of holding the same ones', function()
    local spec = fx.galaxy({ density = 0.1, speed = 1 })
    local first = star_set(spec, 0)
    local later = star_set(spec, 2600)

    local kept, gone, fresh = 0, 0, 0
    for key in pairs(first) do
      if later[key] then
        kept = kept + 1
      else
        gone = gone + 1
      end
    end
    for key in pairs(later) do
      if not first[key] then
        fresh = fresh + 1
      end
    end
    assert.is_true(gone > kept, 'most of the stars that were lit should have gone out')
    assert.is_true(fresh > 0, 'new cells should have been drawn')
  end)

  -- Births are spread through the cycle, so the field never pulses in unison.
  it('does not light and extinguish the whole field together', function()
    local spec = fx.galaxy({ density = 0.3, speed = 1 })
    for _, time in ipairs({ 0, 120, 240, 360, 480, 620, 750, 880 }) do
      local _, n = star_set(spec, time)
      assert.is_true(n > 0, 'the field should never be entirely dark, at t=' .. time)
    end
  end)

  -- Fading from whatever was under the cell is what makes a star appear out of
  -- the background and sink back into it, rather than popping.
  it('fades up from what was under the cell and back down to it', function()
    local spec = fx.galaxy({ density = 1, speed = 1 })
    local lit = nil
    for row = 1, 24 do
      for col = 1, 80 do
        local a = spec.fn(cell(row, col), ctx(0))
        local b = spec.fn(cell(row, col), ctx(260))
        if a ~= nil and b ~= nil and color.luma(a) ~= color.luma(b) then
          lit = { row, col }
          break
        end
      end
      if lit then
        break
      end
    end
    assert.is_truthy(lit, 'a dense field should have a star whose brightness moves')

    local over_white = spec.fn(cell(lit[1], lit[2], { color = { r = 255, g = 255, b = 255 } }), ctx(0))
    local over_black = spec.fn(cell(lit[1], lit[2]), ctx(0))
    assert.is_true(color.luma(over_white) > color.luma(over_black), 'the fade should start from the surface')
  end)

  it('is deterministic for a given injected time', function()
    local spec = fx.galaxy({ density = 1 })
    assert.same(spec.fn(cell(4, 4), ctx(250)), spec.fn(cell(4, 4), ctx(250)))
  end)

  it('keeps off cells with no colour of their own when told to', function()
    local spec = fx.galaxy({ density = 1, transparent = false })
    local _, n = star_set(spec, 0, { transparent = true })
    assert.equals(0, n)
  end)

  it('rejects a density outside 0..1', function()
    assert.is_false((pcall(fx.galaxy, { density = 2 })))
  end)
end)
