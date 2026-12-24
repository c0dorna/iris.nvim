---The values that travel along a wire.
---
---A `field` is a scalar per cell and a `color` is an rgb per cell, but both are
---carried the same way: an accessor plus an optional constant. The constant is
---what lets one port take either a number or a field without the node that
---reads it caring which it got, and it is also the fast path, since a constant
---never pays for a call.
---
---Two kinds of field exist behind that accessor:
---
---  procedural   computed on the spot from row and col. `noise`, `gradient`
---               and `wave`. Cheap pointwise, no memory.
---  materialized a sparse table built once per frame, read as a lookup.
---               `shape` and `loop`.
---
---`shape` has to be materialized and the reason is arithmetic. Asking every
---cell which hits are near it costs cells times hits: an 84x24 pane with 200
---hits is 400k distance checks a frame. Scattering instead, rasterizing each
---hit's shape into a sparse table, costs hits times shape area, about 5,600
---writes for the same scene, and makes the per-cell read one lookup.
local M = {}

---Cells are keyed into one flat table. A terminal is never this wide, and one
---multiply beats a table of tables per row.
M.STRIDE = 4096

---@class IrisValue
---@field at fun(row: number, col: number): any
---@field const? any Present when the value is the same everywhere
---@field cells? table<number, number> Present when materialized

---@param key number
---@return number row
---@return number col
function M.unkey(key)
  local row = math.floor(key / M.STRIDE)
  return row, key - row * M.STRIDE
end

---@param row number
---@param col number
---@return number
function M.key(row, col)
  return row * M.STRIDE + col
end

---A value that is the same at every cell.
---@param value any
---@return IrisValue
function M.const(value)
  return {
    const = value,
    at = function()
      return value
    end,
  }
end

---A value computed per cell.
---@param fn fun(row: number, col: number): any
---@return IrisValue
function M.of(fn)
  return { at = fn }
end

---A value held in a sparse table, with `outside` everywhere the table is
---silent. Reading is one lookup, which is the whole point of materializing.
---@param cells table<number, number>
---@param outside? any Defaults to 0
---@return IrisValue
function M.sparse(cells, outside)
  outside = outside == nil and 0 or outside
  return {
    cells = cells,
    at = function(row, col)
      local v = cells[row * M.STRIDE + col]
      if v == nil then
        return outside
      end
      return v
    end,
  }
end

---Reads a value at a cell, taking the constant when there is one.
---@param value IrisValue|nil
---@param row number
---@param col number
---@return any
function M.at(value, row, col)
  if value == nil then
    return nil
  end
  if value.const ~= nil then
    return value.const
  end
  return value.at(row, col)
end

---Wraps a bare Lua number as a value, so a port that takes `number` or `field`
---can hand its reader one shape.
---@param value any
---@return IrisValue
function M.lift(value)
  if type(value) == 'table' and value.at ~= nil then
    return value
  end
  return M.const(value)
end

---@param v number
---@return number
function M.clamp01(v)
  if v < 0 then
    return 0
  end
  if v > 1 then
    return 1
  end
  return v
end

return M
