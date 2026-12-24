local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

---Reads a Lua-ish literal: a number, `true` or `false`, a quoted string, a
---bare `#rrggbb`, or a bare word. Command lines are not Lua, so this stays
---deliberately small. The booleans are here because `transparent=false` is
---typed far more often than it is written in Lua, and a bare word would be
---rejected by the constructor as a non-boolean.
---@param text string
---@return number|string|boolean
local function literal(text)
  local number = tonumber(text)
  if number ~= nil then
    return number
  end
  if text == 'true' or text == 'false' then
    return text == 'true'
  end
  local quoted = text:match("^'(.*)'$") or text:match('^"(.*)"$')
  return quoted or text
end

---Splits an argument list on commas that are not inside brackets or quotes.
---@param text string
---@return string[]
local function split_args(text)
  local out, depth, quote, current = {}, 0, nil, {}
  for i = 1, #text do
    local c = text:sub(i, i)
    if quote ~= nil then
      if c == quote then
        quote = nil
      end
      current[#current + 1] = c
    elseif c == "'" or c == '"' then
      quote = c
      current[#current + 1] = c
    elseif c == '(' or c == '{' or c == '[' then
      depth = depth + 1
      current[#current + 1] = c
    elseif c == ')' or c == '}' or c == ']' then
      depth = depth - 1
      current[#current + 1] = c
    elseif c == ',' and depth == 0 then
      out[#out + 1] = table.concat(current)
      current = {}
    else
      current[#current + 1] = c
    end
  end
  out[#out + 1] = table.concat(current)

  local trimmed = {}
  for _, piece in ipairs(out) do
    piece = vim.trim(piece)
    if piece ~= '' then
      trimmed[#trimmed + 1] = piece
    end
  end
  return trimmed
end

---Parses one effect call: `brightness`, `brightness(0.3)`, or
---`toward(hue=120, amount=0.5)`.
---@param text string
---@return { name: string, positional: number|nil, named: table|nil }|nil call
---@return string|nil err
function M.call(text)
  local name, args = text:match('^([%a_][%w_]*)%s*%((.*)%)$')
  if name == nil then
    name = text:match('^([%a_][%w_]*)$')
    if name == nil then
      return nil, 'cannot read `' .. text .. '` as an effect'
    end
    return { name = name }
  end

  local positional, named = nil, nil
  for _, arg in ipairs(split_args(args)) do
    local key, value = arg:match('^([%a_][%w_]*)%s*=%s*(.+)$')
    if key ~= nil then
      named = named or {}
      named[key] = literal(value)
    elseif positional ~= nil or named ~= nil then
      return nil, '`' .. name .. '` takes one bare value; name the rest, as in speed=2'
    else
      local number = tonumber(arg)
      if number == nil then
        return nil, '`' .. name .. '` got a non-numeric value `' .. arg .. '`'
      end
      positional = number
    end
  end

  return { name = name, positional = positional, named = named }
end

---Parses a whole command tail: a target followed by a comma-separated list of
---effect calls.
---
---    window brightness(0.3), saturation(0.4)
---    cursor rainbow(speed=2, min_saturation=0.8)
---    background oceanic
---    group:airline toward(hue=200)
---
---@param text string
---@return { target: string, effects: IrisEffect[] }|nil parsed
---@return string|nil err
function M.command(text)
  local target, rest = vim.trim(text):match('^([%a_][%w_:%-]*)%s+(.+)$')
  if target == nil then
    return nil, 'usage: :Iris <target> <effect>[(args)], <effect>[(args)]'
  end

  local fx = require('iris.fx')
  local recipes = require('iris.recipes')
  local node = require('iris.node')
  local effects, graphs = {}, {}
  for _, piece in ipairs(split_args(rest)) do
    local call, err = M.call(piece)
    if call == nil then
      return nil, err
    end

    -- A recipe is a wiring of nodes, and it answers to the same spelling an
    -- effect did, so nothing a user types has to change to reach one.
    if recipes[call.name] ~= nil and call.name ~= 'names' then
      local opts = call.named or {}
      if call.positional ~= nil then
        local key = M.PRIMARY[call.name]
        if key == nil then
          return nil, '`' .. call.name .. '` has no bare value; name one, as in speed=2'
        end
        opts[key] = call.positional
      end
      local wired_ok, wired = pcall(recipes[call.name], opts)
      if not wired_ok then
        return nil, type(wired) == 'table' and wired.message or tostring(wired)
      end
      graphs[#graphs + 1] = wired
    elseif M.standalone(call.name) then
      -- A node that ends in a colour is a whole wiring by itself, so the
      -- vocabulary is reachable from here and not only through a recipe.
      local opts = call.named or {}
      if call.positional ~= nil then
        local key = M.PRIMARY[call.name]
        if key == nil then
          return nil, '`' .. call.name .. '` has no bare value; name one, as in shift=60'
        end
        opts[key] = call.positional
      end
      local built_ok, built = pcall(node[call.name], opts)
      if not built_ok then
        return nil, type(built) == 'table' and built.message or tostring(built)
      end
      graphs[#graphs + 1] = built
    else
      local constructor = fx.get(call.name)
      if constructor == nil then
        return nil, 'unknown effect `' .. call.name .. '`'
      end

      -- Named arguments go straight to the constructor, which is the only form
      -- that reaches every parameter. A bare value goes through `build`, which
      -- knows whether this effect takes a scalar or a table.
      local built_ok, built
      if call.named ~= nil then
        built_ok, built = pcall(constructor, call.named)
      else
        built_ok, built = pcall(fx.build, call.name, call.positional)
      end

      if not built_ok then
        return nil, type(built) == 'table' and built.message or tostring(built)
      end
      if built == nil then
        return nil, 'unknown effect `' .. call.name .. '`'
      end
      effects[#effects + 1] = built
    end
  end

  if #effects == 0 and #graphs == 0 then
    return nil, 'no effects given'
  end
  return { target = target, effects = effects, graphs = graphs }
end

---Whether a name is a node that can stand as a whole wiring: one whose
---default output is already a colour, so nothing has to be wired after it.
---@param name string
---@return boolean
function M.standalone(name)
  local spec = require('iris.node').spec(name)
  return spec ~= nil and (spec.outputs.out == 'color' or spec.outputs.out == 'paint')
end

---The one parameter a recipe or node takes as a bare value, so `rain(0.03)`
---and `brightness(0.4)` both mean the thing a reader would guess.
---@type table<string, string>
M.PRIMARY = {
  brightness = 'factor',
  saturation = 'factor',
  temperature = 'shift',
  hue = 'shift',
  toward = 'amount',
  colorize = 'cutoff',
  galaxy = 'density',
  glint = 'speed',
  oceanic = 'frequency',
  rain = 'density',
  rainbow = 'speed',
  solar = 'scale',
  static = 'amount',
  dim = 'factor',
}

---Subcommands the command takes beside a target.
---@type string[]
M.SUBCOMMANDS = { 'enable', 'disable', 'toggle', 'refresh', 'inspect', 'tune', 'apply', 'reset' }

---Values a parameter accepts, where it is not a number.
local ENUMS = {
  blend = { 'over', 'multiply', 'screen', 'add' },
  transparent = { 'true', 'false' },
}

---Every parameter an effect takes, including the ones every position-driven
---effect shares. Built from the spec the constructor returns, so a new effect
---completes without anything being listed twice.
---@param name string
---@return string[]
function M.parameters(name)
  local recipes = require('iris.recipes')
  if recipes.params[name] ~= nil then
    return recipes.params[name]
  end
  local spec = require('iris.node').spec(name)
  if spec ~= nil then
    local keys = vim.tbl_keys(spec.inputs)
    table.sort(keys)
    return keys
  end
  local fx = require('iris.fx')
  local built_ok, built = pcall(fx.build, name)
  if not built_ok or built == nil then
    return {}
  end

  local out = vim.tbl_keys(built.params or {})
  if built.kind ~= 'recolor' then
    for _, shared in ipairs({ 'blend', 'alpha' }) do
      if not vim.tbl_contains(out, shared) then
        out[#out + 1] = shared
      end
    end
  end
  table.sort(out)
  return out
end

---@param candidates string[]
---@param prefix string
---@param head? string Put back in front of each candidate, for completion mid-token
---@return string[]
local function starting_with(candidates, prefix, head)
  local out = {}
  for _, candidate in ipairs(candidates) do
    if vim.startswith(candidate, prefix) then
      out[#out + 1] = (head or '') .. candidate
    end
  end
  return out
end

---Which effect has a bracket open, looking at the whole line rather than at
---the word being typed. A parameter half-written after a comma and a space
---arrives as its own word, with the bracket two words back.
---@param line string
---@return string|nil
local function open_call(line)
  local open, depth = nil, 0
  for i = 1, #line do
    local c = line:sub(i, i)
    if c == '(' then
      depth = depth + 1
      if depth == 1 then
        open = line:sub(1, i - 1):match('([%a_][%w_]*)%s*$')
      end
    elseif c == ')' then
      depth = math.max(0, depth - 1)
      if depth == 0 then
        open = nil
      end
    end
  end
  return open
end

---Completions for a command line, so every target, effect and parameter is a
---`<Tab>` away at any point rather than something to be looked up.
---
---Neovim replaces whole whitespace-delimited words, so the part of the current
---word before the parameter being typed is handed back in front of each
---candidate. Without that, completing inside brackets would swallow the
---effect name.
---@param line string The whole command line, `:Iris` included
---@return string[]
function M.complete(line)
  local args = vim.split(line, '%s+')
  local current = args[#args] or ''

  local effect = open_call(line)
  if effect ~= nil then
    local key, typed = current:match('([%a_][%w_]*)%s*=%s*([%w_]*)$')
    if key ~= nil and ENUMS[key] ~= nil then
      return starting_with(ENUMS[key], typed, current:sub(1, #current - #typed))
    end

    local head, partial = current:match('^(.*[(,]%s*)([%w_]*)$')
    if head == nil then
      head, partial = '', current
    end
    return starting_with(
      vim.tbl_map(function(param)
        return param .. '='
      end, M.parameters(effect)),
      partial,
      head
    )
  end

  if #args <= 2 then
    local targets = require('iris.adapters').kinds()
    return starting_with(vim.list_extend(vim.list_extend({}, targets), M.SUBCOMMANDS), current)
  end
  if args[2] == 'apply' and #args == 3 then
    return starting_with(require('iris.adapters').kinds(), current)
  end
  -- A name can be both a recipe and a pure transform; it completes once.
  local seen, names = {}, {}
  local standalone = {}
  for _, name in ipairs(require('iris.node').names()) do
    if M.standalone(name) then
      standalone[#standalone + 1] = name
    end
  end
  for _, list in ipairs({ require('iris.recipes').names(), standalone, require('iris.fx').names() }) do
    for _, name in ipairs(list) do
      if not seen[name] then
        seen[name] = true
        names[#names + 1] = name
      end
    end
  end
  table.sort(names)
  return starting_with(names, current)
end

return M
