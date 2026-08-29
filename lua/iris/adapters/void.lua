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

---Paints the empty space past end of line. Only `field` output lands here: a
---point effect is a foreground on text, and there is no text in the void.
---One extmark per row, with contiguous same-colour columns collapsed into one
---chunk, which is why this costs 0.02ms for a screen rather than 1.46ms.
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
    names[i] = 'IrisVoid' .. i
    generated[names[i]] = true
    vim.api.nvim_set_hl(0, names[i], { bg = color.rgb_to_num(rgb) })
  end

  local last = vim.api.nvim_buf_line_count(target.buf)
  for row = 1, target.viewport.height do
    local line_nr = target.viewport.topline + row - 1
    if line_nr > last then
      break
    end
    local text = vim.api.nvim_buf_get_lines(target.buf, line_nr - 1, line_nr, false)[1] or ''
    local start_col = #text + 1
    local cells = field.cells[row]
    if cells ~= nil and start_col <= target.viewport.width then
      -- Collapse runs of one palette entry into a single chunk, so a flat
      -- region costs one chunk instead of one per column.
      local chunks, run_index, run_len = {}, nil, 0
      for col = start_col, target.viewport.width do
        local index = cells[col]
        if index ~= run_index then
          if run_index ~= nil then
            chunks[#chunks + 1] = { string.rep(' ', run_len), names[run_index] }
          end
          run_index, run_len = index, 0
        end
        run_len = run_len + 1
      end
      if run_index ~= nil then
        chunks[#chunks + 1] = { string.rep(' ', run_len), names[run_index] }
      end

      if #chunks > 0 then
        vim.api.nvim_buf_set_extmark(target.buf, ns, line_nr - 1, 0, {
          virt_text = chunks,
          virt_text_win_col = start_col - 1,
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

---Releases every group this adapter published; see the note in `cells`.
function M.cleanup()
  for name in pairs(generated) do
    vim.api.nvim_set_hl(0, name, {})
  end
  generated = {}
end

return M
