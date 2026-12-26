---Compiles a wiring of nodes into something cheap to run, then runs it.
---
---Compilation happens once per distinct wiring, never per frame. It flattens
---the tree into an evaluation order, resolves every input to a literal, a
---default or a producer, type checks each wire, and reports a mismatch once,
---naming the node, the port and what it got.
---
---Evaluation runs that order once per target per frame. Each node returns a
---value; a `field` or `colour` value is an accessor, so the per-cell work
---lives inside the accessor chain rather than in a second pass over nodes.
---Nothing in this module allocates per cell.
local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')
local node = require('iris.node')
local value = require('iris.nodes.value')

---@class IrisCompiled
---@field order IrisNode[] Producers before consumers
---@field wires table<number, table<string, any>> Per node, port to literal or producer index
---@field index table<table, number> Node identity to position in `order`
---@field multi table<number, boolean> Whether a node declares several outputs
---@field root number Index of the node whose value is the graph's result
---@field port string Which output of the root to read
---@field animated boolean
---@field reads_position boolean

---@param message string
local function fail(message)
  error(error_module.new(const.code.INVALID_EFFECT, message))
end

---Flattens the tree depth first, so a node is always placed after everything
---it reads. Shared subgraphs land once, which is what makes a node hoisted to
---a local and used twice cost once.
---@param root IrisNode
---@return IrisCompiled
local function flatten(root)
  local order, index, wires = {}, {}, {}
  local visiting = {}

  local function visit(n)
    if index[n] ~= nil then
      return index[n]
    end
    if visiting[n] then
      fail(('%s: the wiring loops back on itself'):format(n.spec.name))
    end
    visiting[n] = true

    local resolved = {}
    for name, port in pairs(n.spec.inputs) do
      local given = n.args[name]
      if given == nil then
        if port.required then
          fail(('%s: input `%s` is required'):format(n.spec.name, name))
        end
        given = port.default
      end
      if given ~= nil then
        local fits, why = node.accepts(given, port)
        if not fits then
          fail(('%s: input `%s` %s'):format(n.spec.name, name, why))
        end
        if node.is(given) then
          resolved[name] = { from = visit(given), port = given.port }
        else
          resolved[name] = { literal = given }
        end
      end
    end

    visiting[n] = nil
    order[#order + 1] = n
    index[n] = #order
    wires[#order] = resolved
    return #order
  end

  local at = visit(root)
  local multi = {}
  for i, n in ipairs(order) do
    local count = 0
    for _ in pairs(n.spec.outputs) do
      count = count + 1
    end
    multi[i] = count > 1
  end
  return { order = order, index = index, wires = wires, multi = multi, root = at, port = root.port or 'out' }
end

---Whether anything in the graph varies with the clock. A graph that does not
---needs no timer: the repaint happens on whatever changed and then stops.
---@param compiled IrisCompiled
---@return boolean
local function animated(compiled)
  local any = false
  -- Producers come before consumers in `order`, so one pass settles it: a node
  -- is animated if it says so or if anything it reads already is.
  for i, n in ipairs(compiled.order) do
    local flag = n.spec.animated
    if type(flag) == 'function' then
      flag = flag(n.args) == true
    end
    flag = flag == true
    if not flag then
      for _, wire in pairs(compiled.wires[i]) do
        if wire.from ~= nil and compiled.order[wire.from].__animated then
          flag = true
          break
        end
      end
    end
    n.__animated = flag
    any = any or flag
  end
  return any
end

---@param n IrisNode
---@return boolean
local function positional(n)
  local flag = n.spec.reads_position
  -- A node may read position only for some arguments: a wave of zero
  -- frequency is the same everywhere, and calling it positional routes a
  -- binding to a target with cells, where group scope cannot mean anything.
  if type(flag) == 'function' then
    return flag(n.args) == true
  end
  return flag == true
end

---Compiles a wiring. Safe to call repeatedly: the result is cached on the root
---node, keyed by nothing else, because a node is an immutable description.
---@param root IrisNode
---@return IrisCompiled
function M.compile(root)
  if not node.is(root) then
    fail('a binding takes a node; got ' .. type(root))
  end
  if root.__compiled ~= nil then
    return root.__compiled
  end

  local compiled = flatten(root)
  local out = node.output_type(root, compiled.port)
  if out ~= 'paint' and out ~= 'color' then
    fail(
      ('a binding has to end in a colour; `%s` outputs %s. Give it to `colorize` or `blend` first.'):format(
        root.spec.name,
        out
      )
    )
  end

  compiled.animated = animated(compiled)
  compiled.reads_position = false
  for _, n in ipairs(compiled.order) do
    if positional(n) then
      compiled.reads_position = true
      break
    end
  end

  root.__compiled = compiled
  return compiled
end

---Hands a node what its port asked for, whatever the wire carried.
---
---A port that takes a field always receives an accessor, so the node reading
---it never branches on whether it got a constant. A port that takes only a
---number always receives a plain number, because asking for one value for the
---whole frame and getting one that varies per cell would quietly use whichever
---cell happened to be read first.
---@param port IrisPort
---@param carried any
---@param produced boolean Whether this came from another node rather than a literal
---@return any
function M.coerce(port, carried, produced)
  local types = port.types
  local first = types[1]
  if first == 'enum' or first == 'fn' or first == 'boolean' or first == 'points' then
    -- `fn` also accepts whatever an envelope returned, which is a function
    return carried
  end
  if vim.tbl_contains(types, 'field') or vim.tbl_contains(types, 'color') or vim.tbl_contains(types, 'paint') then
    if type(carried) == 'string' then
      return value.const(require('iris.color').hex_to_rgb(carried))
    end
    if type(carried) == 'function' then
      return carried
    end
    return value.lift(carried)
  end
  -- number only
  if produced and type(carried) == 'table' then
    return carried.const
  end
  return carried
end

---Runs a compiled graph for one target and one frame.
---
---`ctx` carries the clock in seconds, the region being painted, and `under`,
---which answers what colour is already on a cell.
---@param compiled IrisCompiled
---@param ctx table
---@return IrisValue result An accessor returning rgb or nil per cell
function M.run(compiled, ctx)
  local slots = {}
  for i, n in ipairs(compiled.order) do
    local resolved = {}
    for name, wire in pairs(compiled.wires[i]) do
      local port = n.spec.inputs[name]
      if wire.literal ~= nil then
        resolved[name] = M.coerce(port, wire.literal, false)
      else
        -- A node that declares several outputs returns them in a table keyed
        -- by name; one that declares a single output returns the value
        -- itself. Which it is comes from the declaration, never from the
        -- shape of what came back, so a points list or an envelope's function
        -- can never be mistaken for a bag of outputs.
        local produced = slots[wire.from]
        resolved[name] = M.coerce(port, compiled.multi[wire.from] and produced[wire.port] or produced, true)
      end
    end
    slots[i] = n.spec.eval(n, ctx, resolved)
  end

  local result = slots[compiled.root]
  return compiled.multi[compiled.root] and result[compiled.port] or result
end

return M
