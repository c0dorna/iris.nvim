local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_err_writeln(require('iris.const.error').import)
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

---@param win number
---@return IrisViewport
local function viewport_of(win)
  return vim.api.nvim_win_call(win, function()
    return {
      topline = vim.fn.line('w0'),
      botline = vim.fn.line('w$'),
      width = vim.api.nvim_win_get_width(win),
      height = vim.api.nvim_win_get_height(win),
    }
  end)
end

---Everything any window shows of a buffer, as one region. Extmarks belong to
---the buffer rather than to a window, so a buffer open in two splits has one
---painted region no matter how many panes there are. Taking the union means
---every pane is fully covered, instead of one arbitrary pane deciding where
---the effect stops and the others showing the seam.
---@param a IrisViewport
---@param b IrisViewport|nil
---@return IrisViewport
local function union(a, b)
  if b == nil then
    return a
  end
  local top, bot = math.min(a.topline, b.topline), math.max(a.botline, b.botline)
  return { topline = top, botline = bot, width = math.max(a.width, b.width), height = bot - top + 1 }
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
