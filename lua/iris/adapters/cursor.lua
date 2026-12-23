local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local config = require('iris.config')

---The group iris derives the cursor colour from. iris never writes this group,
---only reads it, which is what keeps `realize` idempotent: the source stays
---pristine no matter how many frames run.
local SOURCE = 'Cursor'

---The group iris publishes and points `guicursor` at.
local TARGET_GROUP = 'IrisCursor'

---Saved `guicursor` from before iris touched it, so clear is exact rather than
---a guess at the default.
---@type string|nil
local original_guicursor = nil

---The colour last published, so an unchanged frame writes nothing. Every write
---to a group `guicursor` points at makes Neovim tell the terminal about it
---again, and a terminal that blinks its cursor usually restarts the blink when
---it hears. Writing on every frame of an animation is what made the cursor
---flicker instead of pulse.
---@type number|nil
local published = nil

---@return { recolor: boolean, spatial: boolean }
function M.capabilities()
  return { recolor = true, spatial = false }
end

---Whether a `guicursor` attribute is a shape or blink setting rather than a
---highlight group name. Everything that is not one of these is a group
---reference, and the group is the only part that is iris's business.
---@param attr string
---@return boolean
local function is_shape_or_blink(attr)
  return attr == 'block'
    or attr == 'none'
    or attr:match('^hor%d+$') ~= nil
    or attr:match('^ver%d+$') ~= nil
    or attr:match('^blinkwait%d+$') ~= nil
    or attr:match('^blinkon%d+$') ~= nil
    or attr:match('^blinkoff%d+$') ~= nil
end

---Repoints every mode block at `IrisCursor`, preserving the shapes and blink
---timings the user configured.
---@param spec string
---@return string
local function repoint(spec)
  local out = {}
  for _, block in ipairs(vim.split(spec, ',', { plain = true })) do
    if block ~= '' then
      local modes, attrs = block:match('^([^:]+):(.*)$')
      if modes == nil then
        out[#out + 1] = block
      else
        local kept = {}
        for _, attr in ipairs(vim.split(attrs, '-', { plain = true })) do
          if is_shape_or_blink(attr) then
            kept[#kept + 1] = attr
          end
        end
        kept[#kept + 1] = TARGET_GROUP
        out[#out + 1] = modes .. ':' .. table.concat(kept, '-')
      end
    end
  end
  return table.concat(out, ',')
end

---The cursor is global and singular: it ignores window scoping entirely, so
---this acts for the current window only. Running it per window would make each
---window's clear undo the previous one's realize.
---@param target IrisTarget
---@param layer IrisLayer
function M.realize(target, layer)
  if target.win ~= vim.api.nvim_get_current_win() then
    return
  end

  local resolved = layer:for_group(SOURCE)
  if resolved == nil then
    return
  end

  -- Quantized for the same reason every spatial target is: a cursor the eye
  -- reads as one smooth sweep does not need every distinct colour on the way,
  -- and each one it skips is one fewer message to the terminal.
  if type(resolved.bg) == 'number' then
    resolved = vim.tbl_extend('force', resolved, {
      bg = color.rgb_to_num(color.quantize(color.num_to_rgb(resolved.bg), config.options.quantize or 64)),
    })
  end
  if resolved.bg ~= published then
    published = resolved.bg
    vim.api.nvim_set_hl(0, TARGET_GROUP, resolved)
  end

  if original_guicursor == nil then
    original_guicursor = vim.o.guicursor
  end
  local repointed = repoint(original_guicursor)
  -- Assigning guicursor every frame would cost a redraw per frame for no change.
  if vim.o.guicursor ~= repointed then
    vim.o.guicursor = repointed
  end
end

---@param target IrisTarget
function M.clear(target)
  if target.win ~= vim.api.nvim_get_current_win() then
    return
  end
  M.cleanup()
end

---Restores `guicursor` and releases `IrisCursor`. Unlike `clear` this ignores
---which window is current, because a reset has to land regardless of focus.
function M.cleanup()
  if original_guicursor ~= nil then
    vim.o.guicursor = original_guicursor
    original_guicursor = nil
  end
  published = nil
  vim.api.nvim_set_hl(0, TARGET_GROUP, {})
end

return M
