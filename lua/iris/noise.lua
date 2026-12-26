local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

---Deterministic 0..1 hash of a lattice point. Sine-based rather than
---integer-mixed: Lua numbers are doubles, and the usual big-prime integer
---mixes overflow 2^53 and stop being deterministic across platforms.
---@param x number
---@param y number
---@return number
---Lattice hashes already computed, as `memo[x][y]`.
---
---A field is sampled per cell but hashed per lattice point, and a smooth one
---visits very few: an oceanic frame on a 120x48 pane makes 69,120 hash calls
---against 208 distinct points, a reuse factor of 332. The hash is pure, so
---remembering it is free of consequence and removes almost all of the trig.
---@type table<number, table<number, number>>
local memo = {}
local remembered = 0

---Panning a field with the clock walks the lattice forever, so the table is
---dropped once it is larger than any frame could need rather than grown
---without bound.
local MEMO_CAP = 8192

---@param x number
---@param y number
---@return number
local function hash(x, y)
  local row = memo[x]
  if row ~= nil then
    local hit = row[y]
    if hit ~= nil then
      return hit
    end
  else
    row = {}
    memo[x] = row
  end
  if remembered >= MEMO_CAP then
    memo = { [x] = row }
    remembered = 0
  end
  local s = math.sin(x * 127.1 + y * 311.7) * 43758.5453
  s = s - math.floor(s)
  row[y] = s
  remembered = remembered + 1
  return s
end

---Smoothstep. Cubic rather than linear so the lattice does not show up as
---visible diamond creases between cells.
---@param t number
---@return number
local function smooth(t)
  return t * t * (3 - 2 * t)
end

---Value noise on a unit lattice, bilinearly interpolated with smoothstep.
---@param x number
---@param y number
---@return number value 0..1
function M.value(x, y)
  local xi, yi = math.floor(x), math.floor(y)
  local u, v = smooth(x - xi), smooth(y - yi)
  local a, b = hash(xi, yi), hash(xi + 1, yi)
  local c, d = hash(xi, yi + 1), hash(xi + 1, yi + 1)
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
end

---Fractal Brownian motion: octaves of value noise at doubling frequency and
---halving amplitude. This is what turns flat noise into something that reads
---as cloud or water rather than television static.
---@param x number
---@param y number
---@param octaves? number Default 3. Each one costs a `value` call per sample.
---@return number value 0..1
function M.fbm(x, y, octaves)
  local sum, amplitude, frequency, total = 0, 1, 1, 0
  for _ = 1, octaves or 3 do
    sum = sum + amplitude * M.value(x * frequency, y * frequency)
    total = total + amplitude
    amplitude = amplitude * 0.5
    frequency = frequency * 2
  end
  return sum / total
end

return M
