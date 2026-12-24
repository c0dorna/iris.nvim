---Colour: the nodes that turn a scalar into something visible, and the pure
---transforms that act on a colour whatever produced it.
---
---Every colour port defaults to `under`, the colour already on the cell. That
---is what makes `n.brightness { factor = 0.5 }` mean "dim what is there",
---with no wiring, while still being an ordinary input anything can drive.
local node = require('iris.node')
local value = require('iris.nodes.value')
local color = require('iris.color')

---@param c any
---@return IrisRgb
local function rgb(c)
  if type(c) == 'string' then
    return color.hex_to_rgb(c)
  end
  return c
end

local under = node.register({
  name = 'under',
  inputs = {},
  outputs = { out = 'color' },
  -- Deliberately not position reading. It depends on what is already on the
  -- cell, which a highlight group has as much as a cell does. Marking it
  -- positional would make every pure recolor chain look spatial and get
  -- routed away from the group targets it is for.
  eval = function(_, ctx, _)
    -- Transparency reads as black plus a flag: there has to be something to
    -- scale, and black is the honest stand-in. Whether an effect is allowed
    -- to touch a transparent cell is the binding's business, not this node's.
    return value.of(function(row, col)
      return ctx.under(row, col)
    end)
  end,
})

---The default source for every colour port.
local UNDER = { types = { 'color' }, default = under() }

node.register({
  name = 'colorize',
  inputs = {
    of = { types = { 'field' }, required = true },
    color = { types = { 'color' }, default = '#ffffff' },
    over = UNDER,
    cutoff = { types = { 'number' }, default = 0.02 },
  },
  outputs = { out = 'paint' },
  eval = function(_, _, inputs)
    -- Coverage, not lightness. A field says how much of itself is here and the
    -- colour says what it is; mixing from what is underneath by that coverage
    -- is what keeps the quiet parts as the theme left them instead of laying
    -- a near-black wash over them. Below the cutoff it paints nothing at all,
    -- which an adapter honours by leaving the cell untouched.
    local of, tint, over, cutoff = inputs.of, inputs.color, inputs.over, inputs.cutoff
    return value.of(function(row, col)
      local coverage = of.at(row, col)
      if coverage < cutoff then
        return nil
      end
      local base = over.at(row, col)
      if base == nil then
        return nil
      end
      return color.mix(base, value.at(tint, row, col), coverage > 1 and 1 or coverage)
    end)
  end,
})

node.register({
  name = 'mix',
  inputs = {
    a = UNDER,
    b = { types = { 'color' }, required = true },
    amount = { types = { 'number', 'field' }, default = 0.5 },
  },
  outputs = { out = 'color' },
  eval = function(_, _, inputs)
    local a, b, amount = inputs.a, inputs.b, inputs.amount
    return value.of(function(row, col)
      local base = a.at(row, col)
      if base == nil then
        return nil
      end
      return color.mix(base, value.at(b, row, col), value.clamp01(amount.at(row, col)))
    end)
  end,
})

node.register({
  name = 'blend',
  inputs = {
    base = UNDER,
    over = { types = { 'color', 'paint' }, required = true },
    mode = { types = { 'enum' }, values = { 'over', 'multiply', 'screen', 'add' }, default = 'over' },
    alpha = { types = { 'number', 'field' }, default = 1 },
  },
  outputs = { out = 'paint' },
  eval = function(_, _, inputs)
    local base, top, mode, alpha = inputs.base, inputs.over, inputs.mode, inputs.alpha
    return value.of(function(row, col)
      local b, t = base.at(row, col), top.at(row, col)
      if t == nil then
        return nil
      end
      if b == nil then
        return t
      end
      return color.blend(b, t, mode, value.clamp01(alpha.at(row, col)))
    end)
  end,
})

---Registers a pure colour transform: colour in, colour out, nothing else.
---@param name string
---@param ports table<string, IrisPort>
---@param apply fun(c: IrisRgb, args: table, row: number, col: number): IrisRgb
local function transform(name, ports, apply)
  local inputs = { color = UNDER }
  for key, port in pairs(ports) do
    inputs[key] = port
  end
  node.register({
    name = name,
    inputs = inputs,
    outputs = { out = 'color' },
    eval = function(_, _, resolved)
      local source = resolved.color
      return value.of(function(row, col)
        local c = source.at(row, col)
        if c == nil then
          return nil
        end
        return apply(c, resolved, row, col)
      end)
    end,
  })
end

transform('brightness', { factor = { types = { 'number', 'field' }, default = 1 } }, function(c, args, row, col)
  -- Multiplicative, never a flat offset. A flat offset punishes colours that
  -- are already dark and clamps a background to black long before body text
  -- is satisfyingly dim, which on a transparent pane reads as a hole.
  return color.scale(c, args.factor.at(row, col))
end)

transform('saturation', { factor = { types = { 'number', 'field' }, default = 1 } }, function(c, args, row, col)
  return color.saturate(c, args.factor.at(row, col))
end)

transform('temperature', { shift = { types = { 'number', 'field' }, default = 0 } }, function(c, args, row, col)
  return color.temperature(c, args.shift.at(row, col))
end)

transform('hue', {
  shift = { types = { 'number', 'field' }, default = 0 },
  min_saturation = { types = { 'number' }, default = 0 },
}, function(c, args, row, col)
  local hsl = color.rgb_to_hsl(c)
  -- A grey has no hue to rotate. `min_saturation` is the one way to make one
  -- take a colour at all, and without it the greys correctly sit still.
  if args.min_saturation > 0 and hsl.s < args.min_saturation then
    hsl.s = args.min_saturation
  end
  hsl.h = hsl.h + args.shift.at(row, col)
  return color.hsl_to_rgb(hsl)
end)

---Signed shortest way round the wheel, so moving a red toward a violet goes
---backwards through magenta rather than the long way through green.
---@param from number
---@param to number
---@return number
local function hue_delta(from, to)
  local d = (to - from) % 360
  return d > 180 and d - 360 or d
end

transform('toward', {
  to = { types = { 'color' } },
  hue = { types = { 'number' } },
  saturation = { types = { 'number' } },
  lightness = { types = { 'number' } },
  amount = { types = { 'number', 'field' }, default = 0.5 },
}, function(c, args, row, col)
  -- One axis at a time, deliberately. Moving two at once hides which one did
  -- what; chaining two of these says it plainly and costs nothing.
  local amount = value.clamp01(args.amount.at(row, col))
  if args.to ~= nil then
    return color.mix(c, rgb(value.at(args.to, row, col)), amount)
  end
  local hsl = color.rgb_to_hsl(c)
  if args.hue ~= nil then
    hsl.h = hsl.h + hue_delta(hsl.h, args.hue) * amount
  elseif args.saturation ~= nil then
    hsl.s = hsl.s + (args.saturation - hsl.s) * amount
  elseif args.lightness ~= nil then
    hsl.l = hsl.l + (args.lightness - hsl.l) * amount
  end
  return color.hsl_to_rgb(hsl)
end)
