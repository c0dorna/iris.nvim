local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local config = require('iris.config')
local groups = require('iris.adapters.groups')
local quantize = require('iris.engine.quantize')

---The named set `chrome` recolours. Configurable as `groups.chrome`, because a
---statusline plugin paints its own groups: vim-airline uses `airline_a` and
---friends, so without that `chrome` looks like it does nothing at all to
---anyone running one.
local SET = 'chrome'

---Rendered segment strings, keyed by window.
---@type table<number, string>
local rendered = {}

---Segment groups this adapter has published, so it can take them back.
---@type table<string, boolean>
local generated = {}

---@return { recolor: boolean, spatial: boolean }
function M.capabilities()
  return { recolor = true, spatial = true }
end

---@param win number
---@return string|nil
function M.segments(win)
  return rendered[win]
end

---Builds the `%#IrisChromeN#` run for one row of chrome, collapsing contiguous
---columns that share a palette entry so a flat region costs one segment.
---@param target IrisTarget
---@param layer IrisLayer
local function render_segments(target, layer)
  local k = config.options.quantize or 64
  -- A statusline is one row, so the palette is a single-row strip.
  local strip = quantize.palette(layer, { width = target.viewport.width, height = 1 }, k, 'at')
  if #strip.colors == 0 then
    rendered[target.win] = nil
    return
  end

  for i, rgb in ipairs(strip.colors) do
    generated['IrisChrome' .. i] = true
    vim.api.nvim_set_hl(0, 'IrisChrome' .. i, { bg = color.rgb_to_num(rgb) })
  end

  local out, run_index, run_len = {}, nil, 0
  for col = 1, target.viewport.width do
    local index = strip.cells[1] and strip.cells[1][col]
    if index ~= run_index then
      if run_index ~= nil then
        out[#out + 1] = '%#IrisChrome' .. run_index .. '#' .. string.rep(' ', run_len)
      end
      run_index, run_len = index, 0
    end
    run_len = run_len + 1
  end
  if run_index ~= nil then
    out[#out + 1] = '%#IrisChrome' .. run_index .. '#' .. string.rep(' ', run_len)
  end

  rendered[target.win] = table.concat(out)
end

---Chrome is editor-level: under `laststatus=3` there is exactly one statusline
---for the whole editor, so this acts for the current window only. Realizing it
---per window would make each window's clear undo the previous one's realize.
---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  if target.win ~= vim.api.nvim_get_current_win() then
    return
  end
  groups.recolor(SET, layer)
  if layer.spatial then
    render_segments(target, layer)
  else
    rendered[target.win] = nil
  end
end

---@param target IrisTarget
function M.clear(target)
  if target.win ~= vim.api.nvim_get_current_win() then
    return
  end
  groups.restore(SET)
  rendered[target.win] = nil
end

---Restores the chrome groups and releases the generated segment groups. Unlike
---`clear` this ignores which window is current, because a reset has to land
---even if focus moved since the paint.
function M.cleanup()
  groups.restore(SET)
  for name in pairs(generated) do
    vim.api.nvim_set_hl(0, name, {})
  end
  generated = {}
  rendered = {}
end

return M
