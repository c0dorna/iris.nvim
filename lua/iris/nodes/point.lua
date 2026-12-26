---Points: a sparse set of hits, and the nodes that make them, multiply them
---and draw them.
---
---A hit is `{ row, col, age, seed, strength }`. `age` runs 0..1 across the
---hit's life, which is what lets a shape grow and fade without anything
---outside it keeping track of time.
local node = require('iris.node')
local value = require('iris.nodes.value')
local noise = require('iris.noise')

---A terminal cell is about twice as tall as it is wide.
local ASPECT = 2.0

---Deterministic 0..1 from three integers. Used for placement and for the
---per-hit variation that keeps a field from pulsing in unison.
---@param a number
---@param b number
---@param c number
---@return number
local function hash01(a, b, c)
  local s = math.sin(a * 127.1 + b * 311.7 + c * 74.7) * 43758.5453
  return s - math.floor(s)
end

---Reads a port that may be a plain number or a function of the hit's age.
---@param v any
---@param age number
---@return number
local function aged(v, age)
  if type(v) == 'function' then
    return v(age)
  end
  if type(v) == 'table' and v.const ~= nil then
    return v.const
  end
  if type(v) == 'table' and v.at ~= nil then
    return v.at(0, 0)
  end
  return v
end

node.register({
  name = 'scatter',
  reads_position = true,
  inputs = {
    -- A field, not just a number, so how many burn at once can itself be
    -- driven: by the clock, to make the field breathe, or across the pane, to
    -- make it denser in one corner than another.
    density = { types = { 'number', 'field' }, default = 0.08 },
    speed = { types = { 'number' }, default = 0.6 },
    seed = { types = { 'number' }, default = 0 },
  },
  outputs = { out = 'points' },
  animated = function(args)
    return (args.speed or 0.6) ~= 0
  end,
  eval = function(_, ctx, inputs)
    -- Placement is hashed from the cell and from which life it is on, not from
    -- the cell alone. That is the difference between hits that are born, burn
    -- and die somewhere else next time, and hits that sit on the same cells
    -- forever only breathing. `density` is how many burn at once; every
    -- position is a candidate on every cycle.
    local density, speed, seed = inputs.density, inputs.speed, inputs.seed
    local flat = density.const
    local hits = {}
    for _, row in ipairs(ctx.rows) do
      for col = 1, ctx.width do
        local offset = hash01(row, col, 3 + seed)
        local phase = ctx.time * speed + offset
        local cycle = math.floor(phase)
        if hash01(row, col, cycle * 2 + 7 + seed) <= (flat or density.at(row, col)) then
          hits[#hits + 1] = {
            row = row,
            col = col,
            age = phase - cycle,
            seed = offset,
            strength = 1,
          }
        end
      end
    end
    return hits
  end,
})

node.register({
  name = 'threshold',
  reads_position = true,
  inputs = {
    of = { types = { 'field' }, required = true },
    above = { types = { 'number' }, default = 0.75 },
    age = { types = { 'field', 'number' }, default = 1 },
  },
  outputs = { out = 'points' },
  eval = function(_, ctx, inputs)
    -- Placement from structure rather than from chance: wherever a field rises
    -- past `above`, there is a hit. Its strength is how far past, normalized,
    -- so a hit on a crest is stronger than one that barely cleared.
    local of, above, age = inputs.of, inputs.above, inputs.age
    local span = 1 - above
    local hits = {}
    for _, row in ipairs(ctx.rows) do
      for col = 1, ctx.width do
        local v = of.at(row, col)
        if v > above then
          hits[#hits + 1] = {
            row = row,
            col = col,
            age = age.at(row, col),
            seed = hash01(row, col, 11),
            strength = span == 0 and 1 or value.clamp01((v - above) / span),
          }
        end
      end
    end
    return hits
  end,
})

node.register({
  name = 'loop',
  inputs = {
    of = { types = { 'points' }, required = true },
    times = { types = { 'number' }, default = 3 },
    delay = { types = { 'number' }, default = 0.25 },
    decay = { types = { 'number' }, default = 0.55 },
  },
  outputs = { out = 'points' },
  eval = function(_, _, inputs)
    -- Each hit echoed behind itself. `delay` is a fraction of a hit's life, so
    -- a repeat is the same hit seen earlier, and `decay` is what each
    -- successive one is worth. This is what makes one raindrop read as
    -- several rings rather than one.
    local of, times, delay, decay = inputs.of, math.max(1, math.floor(inputs.times)), inputs.delay, inputs.decay
    local out = {}
    for _, hit in ipairs(of) do
      local weight = 1
      for k = 0, times - 1 do
        local age = hit.age - k * delay
        if age >= 0 and age <= 1 then
          out[#out + 1] = {
            row = hit.row,
            col = hit.col,
            age = age,
            seed = hit.seed,
            strength = hit.strength * weight,
          }
        end
        weight = weight * decay
      end
    end
    return out
  end,
})

node.register({
  name = 'shape',
  reads_position = true,
  inputs = {
    at = { types = { 'points' }, required = true },
    kind = { types = { 'enum' }, values = { 'dot', 'ring', 'square', 'cross' }, default = 'dot' },
    radius = { types = { 'number', 'fn' }, default = 0 },
    fade = { types = { 'number', 'fn' }, default = 1 },
    thickness = { types = { 'number' }, default = 0.9 },
  },
  outputs = { out = 'field' },
  eval = function(_, ctx, inputs)
    -- Scattered, not gathered. Asking every cell which hits are near it costs
    -- cells times hits; rasterizing each hit's shape into a sparse table costs
    -- hits times shape area, and makes the per-cell read one lookup.
    local hits, kind = inputs.at, inputs.kind
    local radius, fade, thick = inputs.radius, inputs.fade, inputs.thickness
    local cells = {}
    local top, bottom, width = ctx.top, ctx.bottom, ctx.width

    for _, hit in ipairs(hits) do
      local r = aged(radius, hit.age)
      local strength = hit.strength * aged(fade, hit.age)
      if strength > 0 then
        if r <= 0 then
          -- A radius of zero is the hit itself: one cell, no rasterizing.
          local k = value.key(hit.row, hit.col)
          if (cells[k] or 0) < strength then
            cells[k] = strength
          end
        else
          local rows = math.max(0, math.floor(r / ASPECT + 0.5))
          local cols = math.max(0, math.floor(r + 0.5))
          for dr = -rows, rows do
            local row = hit.row + dr
            if row >= top and row <= bottom then
              for dc = -cols, cols do
                local col = hit.col + dc
                if col >= 1 and col <= width then
                  local dx, dy = dc / r, dr * ASPECT / r
                  local d = math.sqrt(dx * dx + dy * dy)
                  local v
                  if kind == 'square' then
                    v = (math.abs(dx) <= 1 and math.abs(dy) <= 1) and 1 or 0
                  elseif kind == 'cross' then
                    v = (dc == 0 or dr == 0) and math.max(0, 1 - d) or 0
                  elseif kind == 'ring' then
                    -- bright at the edge, hollow in the middle
                    v = math.max(0, 1 - math.abs(1 - d) / math.max(0.001, thick))
                  else
                    v = math.max(0, 1 - d)
                  end
                  if v > 0 then
                    local k = value.key(row, col)
                    local lit = v * strength
                    if (cells[k] or 0) < lit then
                      cells[k] = lit
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
    return value.sparse(cells, 0)
  end,
})

node.register({
  name = 'noise_at',
  reads_position = true,
  inputs = {
    at = { types = { 'points' }, required = true },
    scale = { types = { 'number' }, default = 1 },
  },
  outputs = { out = 'field' },
  eval = function(_, _, inputs)
    -- Each hit lit by its own value rather than by a shape, for the looks that
    -- want speckle without geometry: television static, grain, dust.
    local cells = {}
    for _, hit in ipairs(inputs.at) do
      cells[value.key(hit.row, hit.col)] = hit.strength
        * noise.value(hit.col * inputs.scale, hit.row * inputs.scale + hit.seed)
    end
    return value.sparse(cells, 0)
  end,
})
