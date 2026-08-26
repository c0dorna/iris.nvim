local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')

---Collapses a layer's spatial output over a viewport into a K-bounded palette
---plus per-cell palette indices. Recolor-only layers produce empty tables and
---cost one nil check per cell. Rows and cols are viewport-relative, 1-based.
---@param layer IrisLayer
---@param viewport IrisViewport
---@param k number
---@return { colors: IrisRgb[], cells: table<number, table<number, number>> }
function M.palette(layer, viewport, k)
  local colors, index_of, cells = {}, {}, {}
  for row = 1, viewport.height do
    for col = 1, viewport.width do
      local rgb = layer:at(row, col)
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
