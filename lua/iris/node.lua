---The node vocabulary: the pieces an effect is built from, and the only thing
---a user wires together.
---
---A node declares named, typed input ports and named output ports. Wiring is
---nesting: a node passed as an input value is that input's source. A subgraph
---used in two places is hoisted to a local and referenced twice; the evaluator
---memoizes by identity, so it is computed once.
---
---```lua
---local n = require('iris.node')
---
---n.colorize {
---  field = n.shape {
---    at = n.threshold { field = n.noise { scale = 8 }, above = 0.93 },
---    kind = 'ring',
---  },
---  color = '#7fb8ff',
---}
---```
---
---Nothing here evaluates. Building a node only records what was asked for;
---`iris.engine.graph` compiles and runs it.
local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')

---Marks a table as a node. A plain table in an input slot is data; a table
---carrying this is a wire.
M.MARK = '__iris_node'

---@alias IrisPortType 'number'|'color'|'field'|'points'|'paint'|'fn'|'enum'|'boolean'

---@class IrisPort
---@field types IrisPortType[] What the port accepts
---@field required? boolean Defaults to false
---@field default? any Used when the port is absent and not required
---@field values? string[] Allowed values, for an `enum` port

---@class IrisNodeSpec
---@field name string
---@field inputs table<string, IrisPort>
---@field outputs table<string, IrisPortType>
---@field scope? 'frame'|'cell'|'auto' Defaults to 'auto': cell if any input is
---  cell scoped or the node reads position, frame otherwise
---@field reads_position? boolean|fun(args: table): boolean Whether the node's
---  output varies with the cell. A predicate when that depends on the
---  arguments, as it does for a wave of zero frequency.
---@field animated? boolean|fun(inputs: table): boolean Whether it varies with time
---@field eval fun(self: IrisNode, ctx: table, inputs: table): any

---@class IrisNode
---@field __iris_node true
---@field spec IrisNodeSpec
---@field args table<string, any> What the caller passed, unresolved
---@field port string Which of the spec's outputs this reference reads
---@field __animated? boolean Filled in by the compiler
---@field __compiled? table Filled in by the compiler

---@param value any
---@return boolean
function M.is(value)
  return type(value) == 'table' and value[M.MARK] == true
end

---Every registered node spec, by name.
---@type table<string, IrisNodeSpec>
local registry = {}

---@param name string
---@return IrisNodeSpec|nil
function M.spec(name)
  return registry[name]
end

---@return string[]
function M.names()
  local out = vim.tbl_keys(registry)
  table.sort(out)
  return out
end

---Whether a value satisfies a port that accepts `types`. A node is accepted
---when the port takes the type that node outputs; the graph compiler does the
---precise check, since only it knows which output is being read.
---What a node reference actually carries on a port.
---
---An output type may depend on the arguments: `envelope` hands back a
---function of age when nothing drives it and a field when something does, and
---declaring one of those always made the other a lie the compiler believed.
---@param ref IrisNode
---@param port? string
---@return string|nil
function M.output_type(ref, port)
  local declared = ref.spec.outputs[port or ref.port or 'out']
  if type(declared) == 'function' then
    return declared(ref.args)
  end
  return declared
end

---@param value any
---@param port IrisPort
---@return boolean
---@return string|nil why
function M.accepts(value, port)
  local types = port.types
  if M.is(value) then
    local out = M.output_type(value)
    if out == nil then
      return false, ('`%s` has no default output; name one with `node:out(...)`'):format(value.spec.name)
    end
    -- A `field` port takes a `number`: a constant is a field that ignores
    -- position, and accepting it is what keeps simple wirings short. The
    -- reverse does not hold. A port that takes only a number is asking for one
    -- value for the whole frame, and handing it something that varies per cell
    -- would silently use whatever cell happened to be asked first.
    for _, t in ipairs(types) do
      if t == out or (t == 'field' and out == 'number') then
        return true
      end
    end
    return false,
      ('expected %s, got a `%s` node which outputs %s'):format(table.concat(types, ' or '), value.spec.name, out)
  end

  local lua = type(value)
  for _, t in ipairs(types) do
    if t == 'number' and lua == 'number' then
      return true
    end
    if t == 'field' and lua == 'number' then
      return true
    end
    if t == 'boolean' and lua == 'boolean' then
      return true
    end
    if t == 'fn' and lua == 'function' then
      return true
    end
    if t == 'color' and (lua == 'string' or (lua == 'table' and value.r ~= nil)) then
      return true
    end
    if t == 'enum' and lua == 'string' then
      if port.values == nil or vim.tbl_contains(port.values, value) then
        return true
      end
      return false, ('expected one of %s, got `%s`'):format(table.concat(port.values, ', '), value)
    end
  end
  return false, ('expected %s, got %s'):format(table.concat(types, ' or '), lua)
end

---Reads a named output of a node, for the nodes that publish more than one.
---@param name string
---@return IrisNode
local function out(self, name)
  if self.spec.outputs[name] == nil then
    error(
      error_module.new(
        const.code.INVALID_EFFECT,
        ('%s: no output named `%s`; it has %s'):format(
          self.spec.name,
          name,
          table.concat(vim.tbl_keys(self.spec.outputs), ', ')
        )
      )
    )
  end
  return setmetatable(
    { [M.MARK] = true, spec = self.spec, args = self.args, port = name, out = out },
    getmetatable(self)
  )
end

---Registers a node kind and returns its constructor. The constructor is also
---published on this module under the spec's name, so `require('iris.node')`
---is the only import a config needs.
---@param spec IrisNodeSpec
---@return fun(args?: table): IrisNode
function M.register(spec)
  if type(spec) ~= 'table' or type(spec.name) ~= 'string' or type(spec.eval) ~= 'function' then
    error(error_module.new(const.code.INVALID_EFFECT, 'node.register: spec needs name, inputs, outputs and eval'))
  end
  spec.inputs = spec.inputs or {}
  spec.outputs = spec.outputs or { out = 'field' }
  registry[spec.name] = spec

  local meta = {
    __index = { out = out },
    __tostring = function(self)
      return 'iris.node(' .. self.spec.name .. ')'
    end,
  }

  local function construct(args)
    args = args == nil and {} or args
    if type(args) ~= 'table' then
      error(error_module.new(const.code.INVALID_EFFECT, spec.name .. ': arguments must be a table'))
    end
    -- Caught here rather than at compile time: a typo in a port name is the
    -- single most common wiring mistake, and the stack is still at the call
    -- site that made it.
    for key in pairs(args) do
      if type(key) == 'string' and spec.inputs[key] == nil then
        local known = vim.tbl_keys(spec.inputs)
        table.sort(known)
        error(
          error_module.new(
            const.code.INVALID_EFFECT,
            ('%s: no input named `%s`; it takes %s'):format(spec.name, key, table.concat(known, ', '))
          )
        )
      end
    end
    return setmetatable({ [M.MARK] = true, spec = spec, args = args, port = 'out', out = out }, meta)
  end

  M[spec.name] = construct
  return construct
end

---Loads every built-in node. Split into files by family so the vocabulary can
---grow without one module becoming the plugin.
---
---Published before the families load, because each of them requires this
---module back to call `register`. Without it that is a cycle: `package.loaded`
---is only set once a module returns, so the families would start loading this
---one a second time.
package.loaded['iris.node'] = M
for _, family in ipairs({ 'source', 'field', 'point', 'color' }) do
  require('iris.nodes.' .. family)
end

return M
