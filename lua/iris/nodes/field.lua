---Field transforms: scalar in, scalar out. These are the pieces that shape a
---source into something with character before it is ever given a colour.
local node = require('iris.node')
local value = require('iris.nodes.value')

node.register({
  name = 'curve',
  inputs = {
    of = { types = { 'field', 'number' }, required = true },
    gamma = { types = { 'number' }, default = 1 },
    from = { types = { 'number' }, default = 0 },
    to = { types = { 'number' }, default = 1 },
    clamp = { types = { 'boolean' }, default = true },
  },
  outputs = { out = 'field' },
  eval = function(_, _, inputs)
    local of, gamma, from, to, clamp = inputs.of, inputs.gamma, inputs.from, inputs.to, inputs.clamp
    -- `from` and `to` are the window of the input that is kept, stretched back
    -- out to 0..1. Narrowing it is what turns a soft noise into distinct
    -- banks with gaps between them, rather than an even haze.
    local span = to - from
    return value.of(function(row, col)
      local v = of.at(row, col)
      v = span == 0 and 0 or (v - from) / span
      if clamp then
        v = value.clamp01(v)
      end
      if gamma ~= 1 then
        v = v < 0 and 0 or v ^ gamma
      end
      return v
    end)
  end,
})

local OPS = {
  add = function(a, b)
    return a + b
  end,
  sub = function(a, b)
    return a - b
  end,
  mul = function(a, b)
    return a * b
  end,
  div = function(a, b)
    return b == 0 and 0 or a / b
  end,
  min = math.min,
  max = math.max,
  -- screen: the complement of multiplying the complements. Two faint fields
  -- brighten each other without either clipping.
  screen = function(a, b)
    return 1 - (1 - a) * (1 - b)
  end,
  diff = function(a, b)
    return math.abs(a - b)
  end,
}

node.register({
  name = 'math',
  inputs = {
    a = { types = { 'field', 'number' }, required = true },
    b = { types = { 'field', 'number' }, default = 0 },
    op = {
      types = { 'enum' },
      values = { 'add', 'sub', 'mul', 'div', 'min', 'max', 'screen', 'diff' },
      default = 'add',
    },
  },
  outputs = { out = 'field' },
  eval = function(_, _, inputs)
    local a, b, op = inputs.a, inputs.b, OPS[inputs.op]
    return value.of(function(row, col)
      return op(a.at(row, col), b.at(row, col))
    end)
  end,
})

node.register({
  name = 'warp',
  inputs = {
    of = { types = { 'field' }, required = true },
    by = { types = { 'field', 'number' }, required = true },
    amount = { types = { 'number' }, default = 8 },
  },
  outputs = { out = 'field' },
  eval = function(_, _, inputs)
    local of, by, amount = inputs.of, inputs.by, inputs.amount
    -- Domain warp: displace where a field is read from, using another field.
    -- This is what stops layered noise from reading as layered noise. The two
    -- axes are offset against each other so the displacement has direction
    -- rather than only pushing along the diagonal.
    return value.of(function(row, col)
      local d = by.at(row, col) - 0.5
      return of.at(row + d * amount * 0.5, col + d * amount)
    end)
  end,
})

local SHAPES = {
  linear = function(t)
    return t
  end,
  smooth = function(t)
    return t * t * (3 - 2 * t)
  end,
  -- rises and falls inside its own life, which is what a thing that is born,
  -- burns and dies needs
  spike = function(t)
    return math.sin(math.pi * t)
  end,
  ease_in = function(t)
    return t * t
  end,
  ease_out = function(t)
    return 1 - (1 - t) * (1 - t)
  end,
}

node.register({
  name = 'envelope',
  inputs = {
    from = { types = { 'number' }, default = 0 },
    to = { types = { 'number' }, default = 1 },
    shape = {
      types = { 'enum' },
      values = { 'linear', 'smooth', 'spike', 'ease_in', 'ease_out' },
      default = 'smooth',
    },
    of = { types = { 'field', 'number' } },
  },
  -- An envelope with no `of` is a function of age, for the ports that hand one
  -- in: `shape`'s radius and fade call it with each hit's own age. Given `of`
  -- it is an ordinary field instead, so the same node serves both, and says
  -- which it is rather than always claiming the first.
  outputs = {
    out = function(args)
      return args.of ~= nil and 'field' or 'fn'
    end,
  },
  eval = function(_, _, inputs)
    local from, to, curve = inputs.from, inputs.to, SHAPES[inputs.shape]
    local map = function(t)
      return from + (to - from) * curve(value.clamp01(t))
    end
    if inputs.of ~= nil then
      local of = inputs.of
      return value.of(function(row, col)
        return map(of.at(row, col))
      end)
    end
    return map
  end,
})
