local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

---The buffer lines a region covers. A region built from real windows carries
---the list, since the lines a window shows are not simply the range between
---its first and its last: a closed fold can hide any number of lines inside
---that range, and painting is per visible line. A synthetic region, such as
---the single row a statusline is, gets the range instead, bounded by its
---height so no caller can ask for more work than it has room to show.
---@param viewport IrisViewport
---@return number[]
function M.rows(viewport)
  if viewport.lines ~= nil then
    return viewport.lines
  end
  local top = viewport.topline or 1
  local bot = math.min(viewport.botline or math.huge, top + math.max(1, viewport.height or 1) - 1)
  local rows = {}
  for row = top, bot do
    rows[#rows + 1] = row
  end
  return rows
end

---Collapses a layer's spatial output over a region into a K-bounded palette
---plus per-cell palette indices.
---
---A layer that cannot answer a query at all is skipped whole, not walked. The
---painter asks four of these per frame and most layers answer one of them, so
---without this a single oceanic field paid for four passes over every visible
---cell and three of them returned nil every time.
---
---Rows are buffer lines, not screen rows. A pattern anchored to the text shows
---the same colour on the same line in every pane that displays it; anchoring it
---to the screen would make two splits on one buffer disagree, and the effect is
---painted once per buffer.
---@param layer IrisLayer
---@param viewport IrisViewport
---@param k number
---@param query? 'at'|'point_at'|'recolor_at' Which query to read; defaults to `at`
---@param channel? 'fg'|'bg' Which channel the caller will write; defaults to `bg`
---@return { colors: IrisRgb[], cells: table<number, table<number, number>> }
function M.palette(layer, viewport, k, query, channel)
  query = query or 'at'
  if layer.answers ~= nil and not layer.answers[query] then
    return { colors = {}, cells = {} }
  end
  local colors, index_of, cells = {}, {}, {}

  -- Quantizing is the single most expensive thing a frame does, more than
  -- evaluating the effect: measured at 2.74 ms against 1.94 ms over 5,520
  -- cells. `color.quantize` is the readable form of this and stays the public
  -- one, but calling it per cell meant a `pow` for the level count, a fresh
  -- closure and a fresh table, 5,520 times each. The arithmetic is lifted out
  -- here and a table is built only when a colour is one not seen yet, which
  -- is at most `k` times however many cells there are.
  local levels = math.max(2, math.floor(k ^ (1 / 3) + 0.5))
  local step = 255 / (levels - 1)
  local floor = math.floor

  ---@param v number
  ---@return number
  local function snap(v)
    local x = floor(v / step + 0.5) * step
    if x <= 0 then
      return 0
    end
    if x >= 255 then
      return 255
    end
    return floor(x)
  end

  for _, row in ipairs(M.rows(viewport)) do
    local line = nil
    for col = 1, viewport.width do
      local rgb = layer[query](layer, row, col, channel)
      if rgb ~= nil then
        local r, g, b = snap(rgb.r), snap(rgb.g), snap(rgb.b)
        local key = r * 65536 + g * 256 + b
        local at = index_of[key]
        if at == nil then
          colors[#colors + 1] = { r = r, g = g, b = b }
          at = #colors
          index_of[key] = at
        end
        if line == nil then
          line = {}
          cells[row] = line
        end
        line[col] = at
      end
    end
  end
  return { colors = colors, cells = cells }
end

return M
