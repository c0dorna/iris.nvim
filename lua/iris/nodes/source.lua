---Sources: the nodes that produce something from nothing but the cell, the
---clock and their own parameters. Everything else in the vocabulary transforms
---what these hand it.
local node = require('iris.node')
local value = require('iris.nodes.value')
local noise = require('iris.noise')

---Cells per pattern unit are measured against this width rather than the
---window's, so a pattern keeps its size whatever shape the pane is. A pattern
---normalized to the pane squashes when the pane is thin.
local REFERENCE = 100

---A terminal cell is about twice as tall as it is wide, so vertical distance
---counts double. Without this every pattern comes out stretched upward.
local ASPECT = 2.0

---@param speed number
---@param ctx table
---@return number
local function phase(speed, ctx)
  return ctx.time * speed
end

node.register({
  name = 'noise',
  inputs = {
    kind = { types = { 'enum' }, values = { 'fbm', 'value', 'white' }, default = 'fbm' },
    scale = { types = { 'number' }, default = 8 },
    octaves = { types = { 'number' }, default = 3 },
    speed = { types = { 'number' }, default = 0 },
    drift = { types = { 'number' }, default = 0 },
    seed = { types = { 'number' }, default = 0 },
    -- Where the field is read from, in pattern units. `speed` and `drift`
    -- pan it with the clock; these pan it with anything, which is how a
    -- burst makes smoke climb on its own age rather than on the time of day.
    offset_x = { types = { 'number' }, default = 0 },
    offset_y = { types = { 'number' }, default = 0 },
  },
  outputs = { out = 'field' },
  reads_position = true,
  animated = function(args)
    return (args.speed or 0) ~= 0 or (args.drift or 0) ~= 0
  end,
  eval = function(_, ctx, inputs)
    local kind, scale, octaves = inputs.kind, inputs.scale, inputs.octaves
    local t, drift, seed = phase(inputs.speed, ctx), inputs.drift * ctx.time, inputs.seed
    if kind == 'white' then
      -- No interpolation: every cell independent. Television static, and the
      -- placement source for anything that wants no spatial structure at all.
      local step = math.floor(t * 60)
      return value.of(function(row, col)
        return noise.value(col * 7.31 + seed + step * 0.137, row * 3.77 + seed * 1.7 + step * 0.911) % 1
      end)
    end
    local octs = kind == 'value' and 1 or octaves
    return value.of(function(row, col)
      local x = (col - 1) / REFERENCE * scale + drift + seed + inputs.offset_x
      local y = (row - 1) / REFERENCE * scale * ASPECT + t + inputs.offset_y
      return noise.fbm(x, y, octs)
    end)
  end,
})

node.register({
  name = 'gradient',
  inputs = {
    axis = { types = { 'enum' }, values = { 'x', 'y', 'radial' }, default = 'y' },
    from = { types = { 'number' }, default = 0 },
    to = { types = { 'number' }, default = 1 },
    scale = { types = { 'number' }, default = 1 },
  },
  outputs = { out = 'field' },
  reads_position = true,
  eval = function(_, ctx, inputs)
    local axis, from, to, scale = inputs.axis, inputs.from, inputs.to, inputs.scale
    local w = math.max(1, ctx.width)
    local h = math.max(1, ctx.height)
    return value.of(function(row, col)
      local t
      if axis == 'x' then
        t = (col - 1) / w
      elseif axis == 'y' then
        t = (row - ctx.top) / h
      else
        local dx, dy = (col - 1) / w - 0.5, ((row - ctx.top) / h - 0.5)
        t = math.min(1, math.sqrt(dx * dx + dy * dy) * 2)
      end
      return from + (to - from) * value.clamp01(t * scale)
    end)
  end,
})

node.register({
  name = 'wave',
  inputs = {
    kind = { types = { 'enum' }, values = { 'sine', 'saw', 'triangle', 'square' }, default = 'sine' },
    axis = { types = { 'enum' }, values = { 'x', 'y', 'radial' }, default = 'x' },
    frequency = { types = { 'number' }, default = 1 },
    speed = { types = { 'number' }, default = 0 },
    phase = { types = { 'number' }, default = 0 },
  },
  outputs = { out = 'field' },
  -- At zero frequency the wave is the same at every cell: a pure oscillator in
  -- time. Saying otherwise sends a binding to a target with cells, where a
  -- `groups` scope has nothing to match against and is quietly lost.
  reads_position = function(args)
    return (args.frequency == nil and 1 or args.frequency) ~= 0
  end,
  animated = function(args)
    return (args.speed or 0) ~= 0
  end,
  eval = function(_, ctx, inputs)
    -- `frequency` is crests per REFERENCE columns, so the swell keeps its size
    -- whatever shape the window is.
    local kind, axis = inputs.kind, inputs.axis
    local freq, off = inputs.frequency, phase(inputs.speed, ctx) + inputs.phase
    return value.of(function(row, col)
      local d
      if axis == 'x' then
        d = (col - 1) / REFERENCE
      elseif axis == 'y' then
        d = (row - 1) / REFERENCE * ASPECT
      else
        local dx = (col - 1 - ctx.width / 2) / REFERENCE
        local dy = (row - ctx.top - ctx.height / 2) / REFERENCE * ASPECT
        d = math.sqrt(dx * dx + dy * dy)
      end
      local p = d * freq + off
      if kind == 'sine' then
        return 0.5 + 0.5 * math.sin(p * 2 * math.pi)
      end
      local f = p - math.floor(p)
      if kind == 'saw' then
        return f
      end
      if kind == 'square' then
        return f < 0.5 and 0 or 1
      end
      return f < 0.5 and f * 2 or 2 - f * 2
    end)
  end,
})

node.register({
  name = 'time',
  inputs = {
    speed = { types = { 'number' }, default = 1 },
    wrap = { types = { 'number' }, default = 0 },
  },
  outputs = { out = 'number' },
  -- A clock at zero is a constant, and a wiring built on one needs no timer.
  animated = function(args)
    return (args.speed == nil and 1 or args.speed) ~= 0
  end,
  eval = function(_, ctx, inputs)
    local t = ctx.time * inputs.speed
    -- `wrap = 0` leaves the clock unbounded, which is what a hue rotation
    -- wants: wrapping it is what puts a visible seam in the cycle.
    if inputs.wrap > 0 then
      t = t % inputs.wrap
    end
    return value.const(t)
  end,
})

node.register({
  name = 'cell',
  inputs = {},
  outputs = { out = 'field', row = 'field', col = 'field', width = 'number', height = 'number' },
  reads_position = true,
  eval = function(_, ctx, _)
    return {
      out = value.of(function(_, col)
        return col
      end),
      row = value.of(function(row)
        return row
      end),
      col = value.of(function(_, col)
        return col
      end),
      width = value.const(ctx.width),
      height = value.const(ctx.height),
    }
  end,
})

node.register({
  name = 'since',
  inputs = {
    -- The age mapped onto a range, so it can drive a port that wants a plain
    -- number: how far a field has climbed, how wide something has opened.
    from = { types = { 'number' }, default = 0 },
    to = { types = { 'number' }, default = 1 },
  },
  outputs = { out = 'number' },
  -- A burst is only ever asked for while it is burning, so this always
  -- varies: without it the scheduler would stop the timer mid-flight.
  animated = true,
  eval = function(_, ctx, inputs)
    -- 0 at the moment the binding fired, 1 at the end of its life, and 0 for
    -- a binding that has no `once` and therefore never ends.
    local age = ctx.age or 0
    return value.const(inputs.from + (inputs.to - inputs.from) * age)
  end,
})

node.register({
  name = 'constant',
  inputs = { value = { types = { 'number', 'color' }, default = 1 } },
  outputs = { out = 'number' },
  eval = function(_, _, inputs)
    return value.const(inputs.value)
  end,
})
