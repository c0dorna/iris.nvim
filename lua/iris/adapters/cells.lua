local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local config = require('iris.config')
local quantize = require('iris.engine.quantize')

local ns = vim.api.nvim_create_namespace('iris:cells')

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

---Defines the K groups a quantized pass references. K groups per frame is the
---whole reason quantization exists: one group per cell would be 1920 groups.
---@param prefix string
---@param colors IrisRgb[]
---@param channel 'fg'|'bg'
---@return string[] names Indexed to match `colors`
local function define_groups(prefix, colors, channel)
  local names = {}
  for i, rgb in ipairs(colors) do
    names[i] = prefix .. i
    generated[names[i]] = true
    vim.api.nvim_set_hl(0, names[i], { [channel] = color.rgb_to_num(rgb) })
  end
  return names
end

---Releases every group this adapter published. Without this the groups outlive
---a reset, and after a colorscheme generation bump they would be read back as
---if they were part of the user's theme.
function M.cleanup()
  for name in pairs(generated) do
    vim.api.nvim_set_hl(0, name, {})
  end
  generated = {}
end

---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  if not layer.spatial then
    return
  end

  local k = config.options.quantize or 64
  local bg = quantize.palette(layer, target.viewport, k, 'at')
  local fg = quantize.palette(layer, target.viewport, k, 'point_at')
  local bg_names = define_groups('IrisCellBg', bg.colors, 'bg')
  local fg_names = define_groups('IrisCellFg', fg.colors, 'fg')

  local last = vim.api.nvim_buf_line_count(target.buf)
  for row = 1, target.viewport.height do
    local line_nr = target.viewport.topline + row - 1
    if line_nr > last then
      break
    end
    local text = vim.api.nvim_buf_get_lines(target.buf, line_nr - 1, line_nr, false)[1] or ''
    for col = 1, math.min(target.viewport.width, #text) do
      -- A point wins the cell when it paints one, since a star is its own
      -- colour; otherwise the field paints the background under the text.
      local group = fg.cells[row] and fg.cells[row][col] and fg_names[fg.cells[row][col]]
        or (bg.cells[row] and bg.cells[row][col] and bg_names[bg.cells[row][col]])
      if group ~= nil then
        vim.api.nvim_buf_set_extmark(target.buf, ns, line_nr - 1, col - 1, {
          end_col = col,
          hl_group = group,
          strict = false,
        })
      end
    end
  end
end

---@param target IrisTarget
function M.clear(target)
  if vim.api.nvim_buf_is_valid(target.buf) then
    vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  end
end

return M
