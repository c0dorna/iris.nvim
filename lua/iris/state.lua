local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

---Whether the editor itself has OS focus. Flipped by FocusGained/FocusLost
---autocmds wired in iris.api. Defaults to true so headless and pre-VimEnter
---calls behave sensibly.
---@type boolean
M.editor_focused = true

---Bumped on ColorScheme. Highlight snapshots and adapter namespaces embed the
---generation in their keys, so a palette change invalidates every cache
---without widening the adapter contract with an invalidate() method.
---@type number
M.generation = 0

local snapshot_cache = { generation = -1, groups = nil }

function M.bump_generation()
  M.generation = M.generation + 1
end

---Prefix every highlight group iris generates carries. The snapshot filters
---these out, which is load-bearing rather than tidy: adapters publish generated
---groups into the global namespace, so without this filter a colorscheme
---generation bump would feed iris's own output back in as the base and every
---later frame would transform an already-transformed colour, permanently.
M.GENERATED_PREFIX = 'Iris'

---One `nvim_get_hl(0, {})` per generation (measured 1.57 ms for 1125 groups),
---shared by compose's base lookup and the window adapter's paint pass.
---Excludes iris-generated groups; see GENERATED_PREFIX.
---@return table<string, table>
function M.hl_snapshot()
  if snapshot_cache.generation ~= M.generation then
    local groups = {}
    for name, def in pairs(vim.api.nvim_get_hl(0, {})) do
      if not vim.startswith(name, M.GENERATED_PREFIX) then
        groups[name] = def
      end
    end
    snapshot_cache = { generation = M.generation, groups = groups }
  end
  return snapshot_cache.groups
end

---The buffer lines a window actually shows, which is not the same as the range
---between the first and the last of them: one closed fold can hide a hundred
---thousand lines inside that range. Painting is per visible line, so the list
---is what bounds the work, and it can never be longer than the window is tall.
---@param height number
---@param top number
---@param bot number
---@return number[]
local function visible_lines(height, top, bot)
  local lines, line = {}, top
  while line <= bot and #lines < height do
    lines[#lines + 1] = line
    local folded = vim.fn.foldclosedend(line)
    line = (folded > 0 and folded or line) + 1
  end
  return lines
end

---@param win number
---@return IrisViewport
local function viewport_of(win)
  return vim.api.nvim_win_call(win, function()
    local height = vim.api.nvim_win_get_height(win)
    local top, bot = vim.fn.line('w0'), vim.fn.line('w$')
    return {
      topline = top,
      botline = bot,
      width = vim.api.nvim_win_get_width(win),
      height = height,
      lines = visible_lines(height, top, bot),
    }
  end)
end

---Everything any window shows of a buffer, as one region. Extmarks belong to
---the buffer rather than to a window, so a buffer open in two splits has one
---painted region no matter how many panes there are. Taking the union means
---every pane is fully covered, instead of one arbitrary pane deciding where
---the effect stops and the others showing the seam.
---
---The union is a list of lines rather than a range: two panes scrolled a
---thousand lines apart show two thin bands, not everything between them.
---@param a IrisViewport
---@param b IrisViewport|nil
---@return IrisViewport
local function union(a, b)
  if b == nil then
    return a
  end
  local seen, lines = {}, {}
  for _, list in ipairs({ a.lines, b.lines }) do
    for _, line in ipairs(list) do
      if not seen[line] then
        seen[line] = true
        lines[#lines + 1] = line
      end
    end
  end
  table.sort(lines)
  return {
    topline = math.min(a.topline, b.topline),
    botline = math.max(a.botline, b.botline),
    width = math.max(a.width, b.width),
    height = a.height + b.height,
    lines = lines,
  }
end

---Structured targets for every listed window. Never bare handles: cells and
---void key off buf and viewport, so the shape exists from day one. Each target
---also carries the union of every window showing its buffer, which is what the
---spatial adapters paint.
---@return IrisTarget[]
function M.window_targets()
  local targets, covered = {}, {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    local viewport = viewport_of(win)
    covered[buf] = union(viewport, covered[buf])
    targets[#targets + 1] = { kind = 'window', win = win, buf = buf, viewport = viewport }
  end
  for _, target in ipairs(targets) do
    target.coverage = covered[target.buf]
  end
  return targets
end

---Snapshot of everything a condition predicate may read, taken with cheap
---probes only. Pure resolution happens downstream of this.
---@param target IrisTarget
---@return IrisTargetState
function M.target_state(target)
  return {
    focused = M.editor_focused and target.win == vim.api.nvim_get_current_win(),
    mode = vim.fn.mode(),
    filetype = vim.bo[target.buf].filetype,
    floating = vim.api.nvim_win_get_config(target.win).relative ~= '',
  }
end

return M
