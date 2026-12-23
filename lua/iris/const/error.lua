local M = {}

---@type string
M.import = 'Error importing `iris.error` module.'

---@type string
M.err_types = 'Error importing `iris.types.error` module inside `iris.error`.'

---Error codes emitted by `iris.error`.
---Stable across releases so integrations can branch on them.
---@enum IrisErrorCode
M.code = {
  UNKNOWN = 0,
  UNHANDLED = 1,
  IMPORT = 2,
  INVALID_CONFIG = 3,
  INVALID_EFFECT = 4,
  INVALID_TARGET = 5,
  INVALID_CONDITION = 6,
  ADAPTER_FAILED = 7,
  FRAME_OVERRUN = 8,
}

return M
