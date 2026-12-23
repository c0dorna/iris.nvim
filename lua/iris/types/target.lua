---@class IrisViewport
---@field topline number First visible buffer line, from `line('w0')`
---@field botline number Last visible buffer line, from `line('w$')`
---@field width number Window width in cells
---@field height number Window height in cells

---@class IrisTarget Structured target, never a bare window handle. The spatial
---kinds key off `buf` and the region they paint.
---@field kind 'window'|'background'|'cells'|'void'|'chrome'|'cursor'
---@field win number Window handle
---@field buf number Buffer handle
---@field viewport IrisViewport What this window shows, and the region a spatial target paints
---@field coverage? IrisViewport What every window showing this buffer shows, together

---@class IrisTargetState Snapshot the resolver evaluates predicates against.
---Built by impure probes, consumed by the pure resolver.
---@field focused boolean Editor has OS focus and this window is current
---@field mode string `vim.fn.mode()` at snapshot time
---@field filetype string
---@field floating boolean
