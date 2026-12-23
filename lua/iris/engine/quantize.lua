local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')

---Collapses a layer's spatial output over a region into a K-bounded palette
---plus per-cell palette indices. A layer with nothing to say for a query
---produces empty tables and costs one nil check per cell.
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
  local top = viewport.topline or 1
  local bot = viewport.botline or (top + (viewport.height or 1) - 1)
  local colors, index_of, cells = {}, {}, {}
  for row = top, bot do
    for col = 1, viewport.width do
      local rgb = layer[query](layer, row, col, channel)
      if rgb ~= nil then
        local q = color.quantize(rgb, k)
        local key = color.rgb_to_num(q)
        if index_of[key] == nil then
          colors[#colors + 1] = q
          index_of[key] = #colors
        end
        cells[row] = cells[row] or {}
        cells[row][col] = index_of[key]
      end
    end
  end
  return { colors = colors, cells = cells }
end

return M
