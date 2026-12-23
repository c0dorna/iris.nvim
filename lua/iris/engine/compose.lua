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
  local effects, fields, points, animated = {}, {}, {}, false
  for bi, binding in ipairs(matched) do
    for _, effect in ipairs(binding.effects) do
      local entry = { binding = bi, effect = effect }
      if effect.kind == 'recolor' then
        effects[#effects + 1] = entry
      elseif effect.kind == 'field' then
        fields[#fields + 1] = entry
      elseif effect.kind == 'point' then
        points[#points + 1] = entry
      end
      animated = animated or effect.animated == true
    end
  end

  ---@class IrisLayer
  ---@field key string Cache key derived from the effect specs
  ---@field animated boolean Whether any composed effect varies with `ctx.time`
  ---@field spatial boolean Whether any composed effect is position-driven
  ---@field errors { binding: number, effect: string, message: string }[]
  local layer = {
    key = cache_key(effects) .. '#' .. cache_key(fields) .. '#' .. cache_key(points),
    animated = animated,
    spatial = #fields > 0 or #points > 0,
    errors = {},
    _cache = {},
    _failed = {},
  }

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

  ---Runs an arbitrary colour through the recolor chain, for consumers whose
  ---colours are not highlight groups: statusline palettes, and any adapter that
  ---owns its own pristine base rather than reading the shared snapshot.
  ---Called as `layer:transform_color(rgb, group, channel)`.
  ---@param rgb IrisRgb
  ---@param group string Name reported to effects through `sample.group`
  ---@param channel 'fg'|'bg'|'sp'
  ---@return IrisRgb
  function layer.transform_color(_, rgb, group, channel)
    return run_chain(rgb, group, channel)
  end

  ---Blends one position-driven effect list into a single colour. Field and
  ---point effects each produce colour independently, so they blend rather than
  ---chain: the first contributor seeds the accumulator and the rest composite
  ---onto it with their own mode and alpha. Failures are contained exactly as
  ---in the recolor chain, recorded once and skipped, never thrown per cell.
  ---@param list { binding: number, effect: IrisEffect }[]
  ---@param row number
  ---@param col number
  ---@return IrisRgb|nil
  local function run_blend(list, row, col)
    local viewport = ctx.target and ctx.target.viewport or {}
    local sample = { row = row, col = col, width = viewport.width or 1, height = viewport.height or 1 }
    local acc = nil
    for _, e in ipairs(list) do
      if not layer._failed[e.effect] then
        local call_ok, out = pcall(e.effect.fn, sample, ctx)
        if call_ok and (out == nil or is_rgb(out)) then
          if out ~= nil then
            acc = acc == nil and out or color.blend(acc, out, e.effect.blend, e.effect.alpha)
          end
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
    return acc
  end

  ---Dense background query, driven by `field` effects. A recolor-only layer
  ---answers nil here by design. Defined with dot syntax and an ignored
  ---receiver to keep luacheck quiet, still called as `layer:at(row, col)`.
  ---@return IrisRgb|nil
  function layer.at(_, row, col)
    return #fields > 0 and run_blend(fields, row, col) or nil
  end

  ---Sparse foreground query, driven by `point` effects. Nil means do not paint.
  ---Added beside `at` rather than widening it into a table, which would have
  ---broken both the layer contract and quantize.
  ---@return IrisRgb|nil
  function layer.point_at(_, row, col)
    return #points > 0 and run_blend(points, row, col) or nil
  end

  return layer
end

return M
