local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')

---Pristine palettes, keyed by theme name. Mandatory rather than an
---optimization: the input to a transform is airline's own published output, so
---transforming the live value would compound on every reapply.
---@type table<string, table>
local pristine = {}

---@return boolean
function M.available()
  return vim.fn.exists('*airline#load_theme') == 1
end

---@param value any
---@return boolean
local function is_hex(value)
  return type(value) == 'string' and value:match('^#%x%x%x%x%x%x$') ~= nil
end

---Transforms every gui colour in an airline palette through the layer.
---Terminal slots are left alone: a cterm index is not a colour iris can
---transform, and guessing one back would corrupt non-truecolor terminals.
---Pure: the input palette is never mutated.
---@param palette table
---@param layer IrisLayer
---@return table
function M.transform(palette, layer)
  local out = {}
  for mode, groups in pairs(palette) do
    if type(groups) ~= 'table' then
      out[mode] = groups
    else
      out[mode] = {}
      for name, slots in pairs(groups) do
        if type(slots) ~= 'table' then
          out[mode][name] = slots
        else
          local copy = vim.deepcopy(slots)
          -- Slots 1 and 2 are guifg and guibg; 3 and 4 are cterm; 5 is opts.
          for i = 1, 2 do
            if is_hex(copy[i]) then
              local channel = i == 1 and 'fg' or 'bg'
              copy[i] = color.rgb_to_hex(layer:transform_color(color.hex_to_rgb(copy[i]), 'AirlinePalette', channel))
            end
          end
          out[mode][name] = copy
        end
      end
    end
  end
  return out
end

---Transforms the active theme's palette and republishes it.
function M.apply()
  if not M.available() then
    return
  end

  local theme = vim.g.airline_theme
  if type(theme) ~= 'string' or theme == '' then
    return
  end

  local key = 'airline#themes#' .. theme .. '#palette'
  local live = vim.g[key]
  if type(live) ~= 'table' then
    return
  end

  if pristine[theme] == nil then
    pristine[theme] = vim.deepcopy(live)
  end

  local layer = require('iris.api').chrome_layer()
  if layer == nil then
    return
  end

  vim.g[key] = M.transform(pristine[theme], layer)
  vim.fn['airline#load_theme']()
end

---Puts the pristine palette back.
function M.restore()
  if not M.available() then
    return
  end
  local theme = vim.g.airline_theme
  if type(theme) == 'string' and pristine[theme] ~= nil then
    vim.g['airline#themes#' .. theme .. '#palette'] = pristine[theme]
    pristine[theme] = nil
    vim.fn['airline#load_theme']()
  end
end

return M
