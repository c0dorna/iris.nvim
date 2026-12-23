local M = {}

local types_ok, _ = pcall(require, 'iris.types.error')
if not types_ok then
  return vim.api.nvim_echo({ { require('iris.const.error').err_types, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')

---Header printed once before the body of every thrown error.
local HEADER = 'There was an error during execution of iris.nvim:'

---Hard stop for `format` so a table that references itself cannot spin forever.
local MAX_DEPTH = 8

---Renders a single value into one human readable line.
---Terminal by construction: it never calls back into `M.throw`, so a
---non-string error cannot bounce between `throw` and `unhandled` until the
---stack overflows.
---@param err any
---@return string
local function render(err)
  if type(err) == 'string' then
    return err
  end

  if type(err) ~= 'table' then
    return tostring(err)
  end

  if type(err.message) ~= 'string' then
    return vim.inspect(err)
  end

  return type(err.code) == 'number' and ('[' .. err.code .. '] ' .. err.message) or err.message
end

---Flattens any throwable into the lines that should be reported to the user.
---@param err IrisThrowable|any The error to render
---@param depth? number Internal recursion guard
---@return string[] lines
function M.format(err, depth)
  depth = depth or 0

  if depth >= MAX_DEPTH then
    return { render(M.unhandled('iris.error.format')) }
  end

  -- A list of errors carries no `message` of its own, so recurse per element.
  if type(err) == 'table' and err.message == nil and #err > 0 then
    local lines = {}
    for _, value in ipairs(err) do
      vim.list_extend(lines, M.format(value, depth + 1))
    end
    return lines
  end

  return { render(err) }
end

---Reports the given error to the user, ending the current execution of iris.nvim.
---@param err IrisThrowable|any The error to throw
---@return string[] lines The lines that were reported
function M.throw(err)
  local lines = M.format(err)

  vim.api.nvim_echo({ { HEADER, 'ErrorMsg' } }, true, {})
  for _, line in ipairs(lines) do
    vim.api.nvim_echo({ { line, 'ErrorMsg' } }, true, {})
  end

  return lines
end

---@param code IrisErrorCode Code of the error
---@param message string Message of the error
---@return IrisError
function M.new(code, message)
  return { code = code, message = message }
end

---@param location string Where the error happens
---@return IrisError
function M.unhandled(location)
  return M.new(const.code.UNHANDLED, 'Unhandled error at `' .. location .. '`')
end

return M
