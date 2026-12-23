local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')

---Channels an effect chain applies to, when the base group carries them.
local CHANNELS = { 'fg', 'bg', 'sp' }

---@param effects { binding: number, effect: IrisEffect }[]
---@return string
local function cache_key(effects)
  local parts = {}
  for _, e in ipairs(effects) do
    parts[#parts + 1] = e.effect.name .. vim.inspect(e.effect.params, { newline = '', indent = '' })
  end
  return table.concat(parts, '|')
end

---@param rgb any
---@return boolean
local function is_rgb(rgb)
  return type(rgb) == 'table' and type(rgb.r) == 'number' and type(rgb.g) == 'number' and type(rgb.b) == 'number'
end

---Builds the colour layer for a matched binding set. The layer is the
---compatibility seam: adapters only ever see for_group/at, so the spatial
---engine slots in behind the same interface later.
---@param matched IrisBinding[]
---@param base fun(name: string): table|nil Base highlight definition lookup
---@param ctx IrisCtx
---@return IrisLayer
function M.layer(matched, base, ctx)
  local effects, animated = {}, false
  for bi, binding in ipairs(matched) do
    for _, effect in ipairs(binding.effects) do
      if effect.kind == 'recolor' then
        effects[#effects + 1] = { binding = bi, effect = effect }
        animated = animated or effect.animated == true
      end
    end
  end

  ---@class IrisLayer
  ---@field key string Cache key derived from the effect specs
  ---@field animated boolean Whether any composed effect varies with `ctx.time`
  ---@field errors { binding: number, effect: string, message: string }[]
  local layer = { key = cache_key(effects), animated = animated, errors = {}, _cache = {}, _failed = {} }

  ---Runs the chain over one channel value. Failures are contained: a broken
  ---effect is recorded once and skipped, never thrown mid-paint.
  ---@param rgb IrisRgb
  ---@param group string
  ---@param channel string
  ---@return IrisRgb
  local function run_chain(rgb, group, channel)
    for _, e in ipairs(effects) do
      if not layer._failed[e.effect] then
        local call_ok, out = pcall(e.effect.fn, { color = rgb, group = group, channel = channel }, ctx)
        if call_ok and is_rgb(out) then
          rgb = out
        else
          layer._failed[e.effect] = true
          layer.errors[#layer.errors + 1] = {
            binding = e.binding,
            effect = e.effect.name,
            message = call_ok and 'returned a non-colour value' or tostring(out),
          }
        end
      end
    end
    return rgb
  end

  ---@param name string
  ---@return table|nil def `nvim_set_hl`-ready, or nil for unknown groups
  function layer:for_group(name)
    if self._cache[name] ~= nil then
      return self._cache[name]
    end
    local def = base(name)
    if def == nil then
      return nil
    end
    if def.link == nil then
      for _, channel in ipairs(CHANNELS) do
        if type(def[channel]) == 'number' then
          def[channel] = color.rgb_to_num(run_chain(color.num_to_rgb(def[channel]), name, channel))
        end
      end
    end
    self._cache[name] = def
    return def
  end

  ---Spatial query, called as `layer:at(row, col)`. Recolor-only layers have no
  ---positional colour, so this is nil here, and adapters must treat nil as "do
  ---not paint". Defined with dot syntax and underscore args only to keep
  ---luacheck quiet about the unused receiver and coordinates.
  ---@return IrisRgb|nil
  function layer.at(_, _row, _col)
    return nil
  end

  return layer
end

return M
