local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local const = require('iris.const.error')

---The properties this effect can pull a colour toward. Exactly one per effect;
---to move two, chain two `toward` effects, which keeps each one's amount
---readable instead of hiding a multi-axis move behind a single number.
local PROPERTIES = { hue = true, saturation = true, lightness = true, color = true }

---Shortest way round the colour wheel from `from` to `to`, in degrees, signed.
---Going the long way looks like the colour is fleeing the target rather than
---approaching it.
---@param from number
---@param to number
---@return number
local function hue_delta(from, to)
  local delta = (to - from) % 360
  if delta > 180 then
    delta = delta - 360
  end
  return delta
end

---Moves a colour a fraction of the way toward a target value on one axis.
---`amount` 0 is identity, 1 lands exactly on the target, and values between
---are the useful range: `toward({ hue = 120, amount = 0.5 })` reads as "make
---this noticeably greener without making it green".
---@param spec { hue?: number, saturation?: number, lightness?: number, color?: string, amount?: number }
---@return IrisEffect
function M.new(spec)
  if type(spec) ~= 'table' then
    error(error_module.new(const.code.INVALID_EFFECT, 'toward: needs a table, e.g. { hue = 120, amount = 0.5 }'))
  end

  local property, target = nil, nil
  for name in pairs(PROPERTIES) do
    if spec[name] ~= nil then
      if property ~= nil then
        error(
          error_module.new(
            const.code.INVALID_EFFECT,
            'toward: name exactly one of hue, saturation, lightness or color; chain two effects to move two axes'
          )
        )
      end
      property, target = name, spec[name]
    end
  end
  if property == nil then
    error(error_module.new(const.code.INVALID_EFFECT, 'toward: needs one of hue, saturation, lightness or color'))
  end

  local amount = spec.amount == nil and 0.5 or spec.amount
  if type(amount) ~= 'number' or amount < 0 or amount > 1 then
    error(error_module.new(const.code.INVALID_EFFECT, 'toward: amount must be a number in 0..1'))
  end

  if property == 'color' then
    if type(target) ~= 'string' or target:match('^#%x%x%x%x%x%x$') == nil then
      error(error_module.new(const.code.INVALID_EFFECT, 'toward: color must be a #rrggbb string'))
    end
  elseif type(target) ~= 'number' then
    error(error_module.new(const.code.INVALID_EFFECT, 'toward: ' .. property .. ' must be a number'))
  end

  local target_rgb = property == 'color' and color.hex_to_rgb(target) or nil

  return {
    kind = 'recolor',
    name = 'toward',
    params = { [property] = target, amount = amount },
    meta = { amount = { min = 0, max = 1, step = 0.05 } },
    fn = function(sample)
      if property == 'color' then
        return color.mix(sample.color, target_rgb, amount)
      end

      local hsl = color.rgb_to_hsl(sample.color)
      if property == 'hue' then
        hsl.h = hsl.h + hue_delta(hsl.h, target) * amount
      else
        local key = property == 'saturation' and 's' or 'l'
        hsl[key] = hsl[key] + (target - hsl[key]) * amount
      end
      return color.hsl_to_rgb(hsl)
    end,
  }
end

return M
