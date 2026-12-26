---Looks built from the vocabulary, and nothing else.
---
---These are not privileged. Every one is a wiring of public nodes that a user
---could have written, and reading one is meant to teach the pieces. They live
---here so a common look is one line rather than ten, and so that replacing the
---effects iris used to ship with primitives could be checked rather than
---asserted: if a recipe could not reproduce one, the split was wrong.
---
---A recipe returns a node. Tune it by passing the parameters it names, or copy
---its body and wire it differently.
local M = {}

local n = require('iris.node')

---@param opts table|nil
---@param defaults table
---@return table
local function with(opts, defaults)
  return vim.tbl_extend('force', defaults, opts or {})
end

---Stars: points born somewhere, burning, dying, and drawn again elsewhere.
---`density` is how many burn at once, not which cells are eligible.
---@param opts? { density: number, speed: number, color: string, seed: number }
---@return IrisNode
function M.galaxy(opts)
  local o = with(opts, { density = 0.08, speed = 0.6, color = '#f2f6ff', seed = 0 })
  return n.colorize({
    of = n.shape({
      at = n.scatter({ density = o.density, speed = o.speed, seed = o.seed }),
      radius = 0,
      -- rises and falls inside its own life, so a star is never simply on
      fade = n.envelope({ from = 0, to = 1, shape = 'spike' }),
    }),
    color = o.color,
  })
end

---Travelling wavefronts, displaced by noise so they bend and break up instead
---of marching as clean stripes. `frequency` is crests per 100 columns.
---@param opts? { speed: number, frequency: number, intensity: number, color: string }
---@return IrisNode
function M.oceanic(opts)
  local o = with(opts, { speed = 0.3, frequency = 2.4, intensity = 0.7, color = '#2bb8c8' })
  return n.colorize({
    of = n.curve({
      of = n.warp({
        of = n.wave({ kind = 'sine', axis = 'x', frequency = o.frequency, speed = o.speed }),
        by = n.noise({ scale = 3, speed = o.speed * 0.3 }),
        amount = 10,
      }),
      -- only the top of the swell shows, so the troughs contribute nothing
      -- and keep the theme's own background
      from = 1 - o.intensity,
      gamma = 1.2,
    }),
    color = o.color,
  })
end

---Slow heat: fractal noise with only its peaks showing.
---@param opts? { speed: number, scale: number, intensity: number, color: string }
---@return IrisNode
function M.solar(opts)
  local o = with(opts, { speed = 0.3, scale = 2.2, intensity = 0.6, color = '#ff8a3d' })
  return n.colorize({
    of = n.curve({
      of = n.noise({ scale = o.scale, speed = o.speed, octaves = 3 }),
      from = 1 - o.intensity,
      gamma = 1.3,
    }),
    color = o.color,
  })
end

---Every colour rotating through the wheel together. Not a primitive: a hue
---shift driven by the clock, which is all it ever was.
---@param opts? { speed: number, min_saturation: number }
---@return IrisNode
function M.rainbow(opts)
  local o = with(opts, { speed = 0.5, min_saturation = 0 })
  -- The clock is left unbounded rather than wrapped. Wrapping it is exactly
  -- what puts a visible seam in the cycle.
  return n.hue({ shift = n.time({ speed = 360 * o.speed }), min_saturation = o.min_saturation })
end

---Drops landing, each throwing rings that spread and fade. The rings are one
---hit repeated behind itself: that is what makes a drop read as rain rather
---than as a single expanding circle.
---@param opts? { density: number, speed: number, rings: number, color: string }
---@return IrisNode
function M.rain(opts)
  local o = with(opts, { density = 0.003, speed = 0.7, rings = 3, strength = 0.45, color = '#9fd8ff' })
  return n.colorize({
    -- `curve` caps how far the colour is allowed to travel from what is
    -- underneath. Without it a ring reaches full coverage and reads as a
    -- block of flat colour rather than as light on top of the text.
    of = n.curve({
      of = n.shape({
        at = n.loop({
          of = n.scatter({ density = o.density, speed = o.speed }),
          times = o.rings,
          delay = 0.2,
          decay = 0.55,
        }),
        kind = 'ring',
        -- thin, or the ring fills in and stops being a ring at all
        thickness = 0.28,
        radius = n.envelope({ from = 0.5, to = 5.5, shape = 'ease_out' }),
        fade = n.envelope({ from = 0.9, to = 0, shape = 'linear' }),
      }),
      to = o.strength,
    }),
    color = o.color,
  })
end

---Television static: white noise with no spatial structure at all.
---@param opts? { speed: number, amount: number, color: string }
---@return IrisNode
function M.static(opts)
  local o = with(opts, { speed = 8, amount = 0.35, color = '#d8e4f0' })
  return n.colorize({
    of = n.curve({ of = n.noise({ kind = 'white', speed = o.speed }), from = 1 - o.amount }),
    color = o.color,
  })
end

---Light moving on water: bright glints where two slow swells agree, which is
---the same wiring as oceanic with the crests picked out rather than the body
---of the wave.
---@param opts? { speed: number, color: string }
---@return IrisNode
function M.glint(opts)
  local o = with(opts, { speed = 0.25, color = '#eaf6ff' })
  local a = n.wave({ kind = 'sine', axis = 'x', frequency = 3.1, speed = o.speed })
  local b = n.wave({ kind = 'sine', axis = 'y', frequency = 2.3, speed = o.speed * 0.7 })
  return n.colorize({
    of = n.curve({ of = n.math({ a = a, b = b, op = 'mul' }), from = 0.72, gamma = 2 }),
    color = o.color,
  })
end

---A burst of smoke that climbs and clears, for a binding with a lifetime.
---
---Everything here is driven by `since`, the binding's own age, not by the
---clock: the field is read from further up as the burst runs, so the smoke
---rises, and the coverage swells and falls inside one life. Give it to a
---binding with `once` and it fires on the condition's rising edge and is gone
---when its time is up.
---@param opts? { color: string, scale: number, rise: number, strength: number, open: number }
---@return IrisNode
function M.smoke(opts)
  local o = with(opts, { color = '#9fb0c4', scale = 5.2, rise = 3.4, strength = 0.95, open = 0.68 })
  local age = n.since()
  return n.colorize({
    of = n.math({
      a = n.curve({
        of = n.noise({
          scale = o.scale,
          octaves = 3,
          -- reading the field from further up as the burst runs is what
          -- makes it climb
          offset_y = n.since({ to = o.rise }),
        }),
        from = 1 - o.open,
      }),
      -- swells fast and clears slower, so it reads as a puff rather than a pulse
      b = n.math({ a = n.envelope({ of = age, shape = 'spike' }), b = o.strength, op = 'mul' }),
      op = 'mul',
    }),
    color = o.color,
  })
end

---Dimming that survives a transparent background, which is where iris started.
---@param opts? { factor: number }
---@return IrisNode
function M.dim(opts)
  return n.brightness({ factor = with(opts, { factor = 0.6 }).factor })
end

---What each recipe takes, for completion and for the help. Listed rather than
---derived: the defaults live inside each function where they are readable, and
---a spec in `graph_spec` fails if this drifts from them.
---@type table<string, string[]>
M.params = {
  dim = { 'factor' },
  galaxy = { 'color', 'density', 'seed', 'speed' },
  glint = { 'color', 'speed' },
  oceanic = { 'color', 'frequency', 'intensity', 'speed' },
  rain = { 'color', 'density', 'rings', 'speed', 'strength' },
  rainbow = { 'min_saturation', 'speed' },
  smoke = { 'color', 'open', 'rise', 'scale', 'strength' },
  solar = { 'color', 'intensity', 'scale', 'speed' },
  static = { 'amount', 'color', 'speed' },
}

---@return string[]
function M.names()
  local out = {}
  for key, v in pairs(M) do
    if type(v) == 'function' and key ~= 'names' then
      out[#out + 1] = key
    end
  end
  table.sort(out)
  return out
end

return M
