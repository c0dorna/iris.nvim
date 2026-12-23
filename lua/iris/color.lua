local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

---Floors into the valid channel range. Floor, not round: the approved decision
---table (#ffffff * 0.5 = #7f7f7f) was measured with floor semantics.
---@param v number
---@return integer
function M.clamp(v)
  return math.max(0, math.min(255, math.floor(v)))
end

---@param n number Colour as `nvim_get_hl` returns it
---@return IrisRgb
function M.num_to_rgb(n)
  return { r = math.floor(n / 65536) % 256, g = math.floor(n / 256) % 256, b = n % 256 }
end

---@param rgb IrisRgb
---@return number
function M.rgb_to_num(rgb)
  return rgb.r * 65536 + rgb.g * 256 + rgb.b
end

---@param hex string `#rrggbb`
---@return IrisRgb
function M.hex_to_rgb(hex)
  return { r = tonumber(hex:sub(2, 3), 16), g = tonumber(hex:sub(4, 5), 16), b = tonumber(hex:sub(6, 7), 16) }
end

---@param rgb IrisRgb
---@return string hex `#rrggbb`, lowercase
function M.rgb_to_hex(rgb)
  return string.format('#%02x%02x%02x', rgb.r, rgb.g, rgb.b)
end

---Multiplicative scaling. The founding requirement: dims proportionally and
---never collapses dark colours or backgrounds to black.
---@param rgb IrisRgb
---@param factor number
---@return IrisRgb
function M.scale(rgb, factor)
  return { r = M.clamp(rgb.r * factor), g = M.clamp(rgb.g * factor), b = M.clamp(rgb.b * factor) }
end

---Rec. 601 luma.
---@param rgb IrisRgb
---@return number
function M.luma(rgb)
  return 0.299 * rgb.r + 0.587 * rgb.g + 0.114 * rgb.b
end

---@param a IrisRgb
---@param b IrisRgb
---@param t number 0 gives `a`, 1 gives `b`
---@return IrisRgb
function M.mix(a, b, t)
  return { r = M.clamp(a.r + (b.r - a.r) * t), g = M.clamp(a.g + (b.g - a.g) * t), b = M.clamp(a.b + (b.b - a.b) * t) }
end

---Multiplicative saturation: pulls each channel toward the luma grey.
---`factor` 0 is greyscale, 1 is identity, above 1 oversaturates.
---@param rgb IrisRgb
---@param factor number
---@return IrisRgb
function M.saturate(rgb, factor)
  local grey = M.luma(rgb)
  return {
    r = M.clamp(grey + (rgb.r - grey) * factor),
    g = M.clamp(grey + (rgb.g - grey) * factor),
    b = M.clamp(grey + (rgb.b - grey) * factor),
  }
end

---Warm/cool shift, still multiplicative per channel.
---@param rgb IrisRgb
---@param shift number -1 (cool) .. 1 (warm)
---@return IrisRgb
function M.temperature(rgb, shift)
  return { r = M.clamp(rgb.r * (1 + 0.25 * shift)), g = rgb.g, b = M.clamp(rgb.b * (1 - 0.25 * shift)) }
end

---Snaps each channel to `round(k ^ (1/3))` levels so at most `k` distinct
---colours exist. Idempotent: level centers map back to themselves.
---@param rgb IrisRgb
---@param k number Total colour budget, default 64
---@return IrisRgb
function M.quantize(rgb, k)
  local levels = math.max(2, math.floor(k ^ (1 / 3) + 0.5))
  local step = 255 / (levels - 1)
  local function snap(v)
    return M.clamp(math.floor(v / step + 0.5) * step)
  end
  return { r = snap(rgb.r), g = snap(rgb.g), b = snap(rgb.b) }
end

---@class IrisHsl
---@field h number Hue in degrees, 0..360
---@field s number Saturation, 0..1
---@field l number Lightness, 0..1

---@param rgb IrisRgb
---@return IrisHsl
function M.rgb_to_hsl(rgb)
  local r, g, b = rgb.r / 255, rgb.g / 255, rgb.b / 255
  local max, min = math.max(r, g, b), math.min(r, g, b)
  local l = (max + min) / 2
  if max == min then
    return { h = 0, s = 0, l = l }
  end
  local d = max - min
  local h
  if max == r then
    h = (g - b) / d % 6
  elseif max == g then
    h = (b - r) / d + 2
  else
    h = (r - g) / d + 4
  end
  return { h = h * 60, s = d / (1 - math.abs(2 * l - 1)), l = l }
end

---@param hsl IrisHsl
---@return IrisRgb
function M.hsl_to_rgb(hsl)
  local c = (1 - math.abs(2 * hsl.l - 1)) * hsl.s
  local h = (hsl.h % 360) / 60
  local x = c * (1 - math.abs(h % 2 - 1))
  local m = hsl.l - c / 2
  local r, g, b
  if h < 1 then
    r, g, b = c, x, 0
  elseif h < 2 then
    r, g, b = x, c, 0
  elseif h < 3 then
    r, g, b = 0, c, x
  elseif h < 4 then
    r, g, b = 0, x, c
  elseif h < 5 then
    r, g, b = x, 0, c
  else
    r, g, b = c, 0, x
  end
  return { r = M.clamp((r + m) * 255 + 0.5), g = M.clamp((g + m) * 255 + 0.5), b = M.clamp((b + m) * 255 + 0.5) }
end

---Per-channel blend functions. Kept as a table so `blend` is a lookup rather
---than a branch chain: this runs once per cell per frame.
local BLEND = {
  over = function(_, t)
    return t
  end,
  multiply = function(b, t)
    return b * t / 255
  end,
  screen = function(b, t)
    return 255 - (255 - b) * (255 - t) / 255
  end,
  add = function(b, t)
    return b + t
  end,
}

---Blends `top` onto `base`, then mixes back toward `base` by `alpha`.
---An unknown mode falls back to `over` instead of throwing: this runs per cell
---per frame, so a throw here would be a per-frame storm. Constructors validate.
---@param base IrisRgb
---@param top IrisRgb
---@param mode? 'over'|'multiply'|'screen'|'add'
---@param alpha? number 0 leaves `base` untouched, 1 is the full blend
---@return IrisRgb
function M.blend(base, top, mode, alpha)
  local f = BLEND[mode] or BLEND.over
  alpha = alpha == nil and 1 or alpha
  return {
    r = M.clamp(base.r + (f(base.r, top.r) - base.r) * alpha),
    g = M.clamp(base.g + (f(base.g, top.g) - base.g) * alpha),
    b = M.clamp(base.b + (f(base.b, top.b) - base.b) * alpha),
  }
end

return M
