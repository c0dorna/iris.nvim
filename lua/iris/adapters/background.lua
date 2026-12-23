local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local surface = require('iris.adapters.surface')

local ns = vim.api.nvim_create_namespace('iris:background')

---Highlight groups this adapter has published, so it can take them back.
---@type table<string, boolean>
local generated = {}

---@return number
function M.namespace()
  return ns
end

---Every effect kind lands here. A target says which cells are touched and
---which channel is written; it never says which effects are allowed.
---@return { recolor: boolean, spatial: boolean }
function M.capabilities()
  return { recolor = true, spatial = true }
end

---Paints the whole pane, behind the text and on through the empty space past end of line, as one continuous surface.
---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  if not (layer.spatial or layer.recolor) then
    return
  end
  surface.paint(target, layer, {
    ns = ns,
    prefix = 'IrisBg',
    generated = generated,
    over_text = true,
    past_text = true,
    point_channel = 'bg',
  })
end

---@param target IrisTarget
function M.clear(target)
  if vim.api.nvim_buf_is_valid(target.buf) then
    vim.api.nvim_buf_clear_namespace(target.buf, ns, 0, -1)
  end
end

---Releases every group this adapter published.
function M.cleanup()
  surface.release(generated)
  generated = {}
end

return M
