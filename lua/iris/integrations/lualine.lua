local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')

---@return boolean
function M.available()
  return (pcall(require, 'lualine'))
end

---@param value any
---@return boolean
local function is_hex(value)
  return type(value) == 'string' and value:match('^#%x%x%x%x%x%x$') ~= nil
end

---Transforms a lualine theme table, shaped
---`{ mode = { section = { fg =, bg =, gui = } } }`. Only fg and bg are colours;
---gui and anything else passes through. Pure: the input is never mutated.
---@param theme table
---@param layer IrisLayer
---@return table
function M.transform(theme, layer)
  local out = {}
  for mode, sections in pairs(theme) do
    if type(sections) ~= 'table' then
      out[mode] = sections
    else
      out[mode] = {}
      for name, section in pairs(sections) do
        if type(section) ~= 'table' then
          out[mode][name] = section
        else
          local copy = vim.deepcopy(section)
          for _, channel in ipairs({ 'fg', 'bg' }) do
            if is_hex(copy[channel]) then
              copy[channel] =
                color.rgb_to_hex(layer:transform_color(color.hex_to_rgb(copy[channel]), 'LualineTheme', channel))
            end
          end
          out[mode][name] = copy
        end
      end
    end
  end
  return out
end

---The transformed active theme, for handing to lualine's `options.theme`.
---@return table|nil
function M.theme()
  local layer = require('iris.api').chrome_layer()
  if layer == nil then
    return nil
  end

  local config_ok, lualine_config = pcall(require, 'lualine.config')
  if not config_ok then
    return nil
  end

  local active = lualine_config.get_config().options.theme
  if type(active) == 'string' then
    local theme_ok, loaded = pcall(require, 'lualine.themes.' .. active)
    if not theme_ok then
      return nil
    end
    active = loaded
  end
  if type(active) ~= 'table' then
    return nil
  end

  return M.transform(active, layer)
end

---Applies the transformed theme and refreshes lualine.
function M.apply()
  if not M.available() then
    return
  end
  local theme = M.theme()
  if theme == nil then
    return
  end
  local setup_ok, lualine = pcall(require, 'lualine')
  if setup_ok then
    lualine.setup({ options = { theme = theme } })
  end
end

return M
