local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local config = require('iris.config')
local quantize = require('iris.engine.quantize')

local ns = vim.api.nvim_create_namespace('iris:void')

---Highlight groups this adapter has published, so it can take them back.
---@type table<string, boolean>
local generated = {}

---@return number
function M.namespace()
  return ns
end

---@return { recolor: boolean, spatial: boolean }
function M.capabilities()
  return { recolor = false, spatial = true }
end

---Paints the empty space past end of line, and whole empty lines.
---
---Both field and point output land here. A field paints a continuous surface;
---a point lights one cell and leaves its neighbours untouched, so an unlit
---cell emits nothing at all and stays as transparent as it started. Since
---there is no text in the void, a point is rendered as a lit cell rather than
---a coloured glyph, composited over black because that is what the terminal
---shows through.
---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  if not layer.spatial then
    return
  end

  local k = config.options.quantize or 64
  local field = quantize.palette(layer, target.viewport, k, 'at')
  local points = quantize.palette(layer, target.viewport, k, 'point_at')
  if #field.colors == 0 and #points.colors == 0 then
    return
  end

  local names = {}
  local function group_for(kind, index, rgb)
    local name = 'IrisVoid' .. kind .. index
    if names[name] == nil then
      names[name] = true
      generated[name] = true
      vim.api.nvim_set_hl(0, name, { bg = color.rgb_to_num(rgb) })
    end
    return name
  end

  local last = vim.api.nvim_buf_line_count(target.buf)
  for row = 1, target.viewport.height do
    local line_nr = target.viewport.topline + row - 1
    if line_nr > last then
      break
    end

    local text = vim.api.nvim_buf_get_lines(target.buf, line_nr - 1, line_nr, false)[1] or ''
    local start_col = math.min(#text, target.viewport.width) + 1
    local field_row, point_row = field.cells[row], points.cells[row]

    -- Walk the void, collecting runs of the same colour. A run ends at a gap
    -- as well as at a colour change: a gap is a cell nothing painted, and it
    -- has to stay genuinely empty rather than be filled with a background.
    local run_group, run_len, run_start = nil, 0, start_col
    local function flush()
      if run_group ~= nil and run_len > 0 then
        vim.api.nvim_buf_set_extmark(target.buf, ns, line_nr - 1, 0, {
          virt_text = { { string.rep(' ', run_len), run_group } },
          virt_text_win_col = run_start - 1,
          strict = false,
        })
      end
      run_group, run_len = nil, 0
    end

    for col = start_col, target.viewport.width do
      -- A point wins the cell: it is its own light source, and the field is
      -- the surface behind it.
      local group = nil
      local pi = point_row and point_row[col]
      if pi ~= nil then
        group = group_for('P', pi, points.colors[pi])
      else
        local fi = field_row and field_row[col]
        if fi ~= nil then
          group = group_for('F', fi, field.colors[fi])
        end
      end

      if group ~= run_group then
        flush()
        run_group, run_start, run_len = group, col, 0
      end
      if group ~= nil then
        run_len = run_len + 1
      end
    end
    flush()
  end
end

---@param target IrisTarget
function M.clear(target)
  if vim.api.nvim_buf_is_valid(target.buf) then
    vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  end
end

---Releases every group this adapter published; see the note in `cells`.
function M.cleanup()
  for name in pairs(generated) do
    vim.api.nvim_set_hl(0, name, {})
  end
  generated = {}
end

return M
