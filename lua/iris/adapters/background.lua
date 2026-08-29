local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
end

local color = require('iris.color')
local config = require('iris.config')
local quantize = require('iris.engine.quantize')

local ns = vim.api.nvim_create_namespace('iris:background')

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

---Releases every group this adapter published.
function M.cleanup()
  for name in pairs(generated) do
    vim.api.nvim_set_hl(0, name, {})
  end
  generated = {}
end

---Paints a field across the whole pane: behind the text and on through the
---empty space past end of line, as one continuous surface.
---
---`cells` colours only where characters are and `void` only where they are
---not, so a field bound to either shows half a wave. This target exists
---because a background is one surface, not two.
---
---Runs of columns sharing a palette entry collapse into a single extmark, so a
---smooth field costs a handful of marks per row rather than one per column.
---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  if not layer.spatial then
    return
  end

  local k = config.options.quantize or 64
  local field = quantize.palette(layer, target.viewport, k, 'at')
  if #field.colors == 0 then
    return
  end

  local names = {}
  for i, rgb in ipairs(field.colors) do
    names[i] = 'IrisBg' .. i
    generated[names[i]] = true
    vim.api.nvim_set_hl(0, names[i], { bg = color.rgb_to_num(rgb) })
  end

  local last = vim.api.nvim_buf_line_count(target.buf)
  for row = 1, target.viewport.height do
    local line_nr = target.viewport.topline + row - 1
    if line_nr > last then
      break
    end

    local cells = field.cells[row]
    if cells ~= nil then
      local text = vim.api.nvim_buf_get_lines(target.buf, line_nr - 1, line_nr, false)[1] or ''
      local text_width = math.min(#text, target.viewport.width)

      -- Behind the text: real highlight over the characters, so the field
      -- shows through as their background while syntax colour stays on top.
      local start_col, run = 1, nil
      local function flush(stop)
        if run ~= nil and names[run] ~= nil then
          vim.api.nvim_buf_set_extmark(target.buf, ns, line_nr - 1, start_col - 1, {
            end_col = stop - 1,
            hl_group = names[run],
            strict = false,
          })
        end
      end
      for col = 1, text_width do
        local index = cells[col]
        if index ~= run then
          flush(col)
          start_col, run = col, index
        end
      end
      flush(text_width + 1)

      -- Past end of line there is nothing to highlight, so the surface has to
      -- be inserted as virtual text instead.
      if text_width < target.viewport.width then
        local chunks, chunk_run, chunk_len = {}, nil, 0
        for col = text_width + 1, target.viewport.width do
          local index = cells[col]
          if index ~= chunk_run then
            if chunk_run ~= nil and names[chunk_run] ~= nil then
              chunks[#chunks + 1] = { string.rep(' ', chunk_len), names[chunk_run] }
            end
            chunk_run, chunk_len = index, 0
          end
          chunk_len = chunk_len + 1
        end
        if chunk_run ~= nil and names[chunk_run] ~= nil then
          chunks[#chunks + 1] = { string.rep(' ', chunk_len), names[chunk_run] }
        end
        if #chunks > 0 then
          vim.api.nvim_buf_set_extmark(target.buf, ns, line_nr - 1, 0, {
            virt_text = chunks,
            virt_text_win_col = text_width,
            strict = false,
          })
        end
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
