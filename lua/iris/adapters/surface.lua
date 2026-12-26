local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local config = require('iris.config')
local quantize = require('iris.engine.quantize')

---The three spatial targets differ in which columns of a line they own and in
---which channel a point writes. Everything else about painting a buffer region
---is the same, so it lives here once: an effect never has to know which of them
---it was bound to.
---
---A cell nothing painted emits nothing at all. That is what keeps a sparse
---effect sparse and a transparent pane transparent, and it is why a run of one
---colour ends at a gap as well as at a colour change.
---@class IrisSurfaceSpec
---@field ns number
---@field prefix string Group-name prefix, so each adapter owns its own groups
---@field generated table<string, boolean> Where to record published groups
---@field over_text boolean Paint the columns where characters are
---@field past_text boolean Paint the columns past end of line
---@field point_channel 'fg'|'bg' Which channel a point effect writes
---@field columns? fun(line_nr: number, text: string, visible: number): table<number, boolean>|nil
---  Restricts painting to the columns this returns, for a target that owns
---  some of a line rather than all of it. Nil means the whole line. `visible`
---  is the last column the pane can show, so a callback that scans the text
---  can stop there rather than walking a line that may be megabytes long.

---@param target IrisTarget
---@param layer IrisLayer
---@param spec IrisSurfaceSpec
function M.paint(target, layer, spec)
  local k = config.options.quantize or 64
  local region = target.viewport
  local field = quantize.palette(layer, region, k, 'at', 'bg')
  local points = quantize.palette(layer, region, k, 'point_at', spec.point_channel)
  local graphs = quantize.palette(layer, region, k, 'graph_at', spec.point_channel)
  local flat = quantize.palette(layer, region, k, 'recolor_at', 'bg')
  if #field.colors == 0 and #points.colors == 0 and #graphs.colors == 0 and #flat.colors == 0 then
    return
  end

  local names = {}
  ---@param kind string
  ---@param index number
  ---@param rgb IrisRgb
  ---@param channel string
  ---@return string
  local function group_for(kind, index, rgb, channel)
    local name = spec.prefix .. kind .. index
    if names[name] == nil then
      names[name] = true
      spec.generated[name] = true
      vim.api.nvim_set_hl(0, name, { [channel] = color.rgb_to_num(rgb) })
    end
    return name
  end

  local last_line = vim.api.nvim_buf_line_count(target.buf)
  for _, line_nr in ipairs(quantize.rows(region)) do
    if line_nr <= last_line then
      local text = vim.api.nvim_buf_get_lines(target.buf, line_nr - 1, line_nr, false)[1] or ''
      local text_width = math.min(#text, region.width)
      local point_row, field_row, flat_row = points.cells[line_nr], field.cells[line_nr], flat.cells[line_nr]
      local graph_row = graphs.cells[line_nr]
      -- A target that owns part of a line says which part; one that owns the
      -- whole line says nothing and pays nothing.
      local owned = spec.columns ~= nil and spec.columns(line_nr, text, region.width) or nil
      if spec.columns == nil or owned ~= nil then
        ---A point is its own light source and takes the cell; a field is the
        ---surface behind it; a recolor is the surface itself, showing wherever
        ---neither of the others reached.
        ---@param col number
        ---@return string|nil
        local function group_at(col)
          if owned ~= nil and not owned[col] then
            return nil
          end
          local gi = graph_row and graph_row[col]
          if gi ~= nil then
            return group_for('G', gi, graphs.colors[gi], spec.point_channel)
          end
          local pi = point_row and point_row[col]
          if pi ~= nil then
            return group_for('P', pi, points.colors[pi], spec.point_channel)
          end
          local fi = field_row and field_row[col]
          if fi ~= nil then
            return group_for('F', fi, field.colors[fi], 'bg')
          end
          local ri = flat_row and flat_row[col]
          return ri ~= nil and group_for('R', ri, flat.colors[ri], 'bg') or nil
        end

        -- Over the text: a real highlight on the characters, so the surface shows
        -- through as their background and syntax colour stays on top.
        if spec.over_text then
          local run, start = nil, 1
          local function flush(stop)
            if run ~= nil and stop > start then
              vim.api.nvim_buf_set_extmark(target.buf, spec.ns, line_nr - 1, start - 1, {
                end_col = stop - 1,
                hl_group = run,
                strict = false,
              })
            end
          end
          for col = 1, text_width do
            local group = group_at(col)
            if group ~= run then
              flush(col)
              run, start = group, col
            end
          end
          flush(text_width + 1)
        end

        -- Past the text there is nothing to highlight, so the surface has to be
        -- inserted as virtual text instead.
        if spec.past_text and text_width < region.width then
          local run, start, len = nil, text_width + 1, 0
          local chunks = {}
          local function flush()
            if run ~= nil and len > 0 then
              chunks[#chunks + 1] = { start, { { string.rep(' ', len), run } } }
            end
          end
          for col = text_width + 1, region.width do
            local group = group_at(col)
            if group ~= run then
              flush()
              run, start, len = group, col, 0
            end
            if group ~= nil then
              len = len + 1
            end
          end
          flush()
          for _, chunk in ipairs(chunks) do
            vim.api.nvim_buf_set_extmark(target.buf, spec.ns, line_nr - 1, 0, {
              virt_text = chunk[2],
              virt_text_win_col = chunk[1] - 1,
              strict = false,
            })
          end
        end
      end
    end
  end
end

---Releases every group an adapter published. Without this the groups outlive a
---reset, and after a colorscheme generation bump they are read back as if they
---were part of the user's theme.
---@param generated table<string, boolean>
function M.release(generated)
  for name in pairs(generated) do
    vim.api.nvim_set_hl(0, name, {})
  end
end

return M
