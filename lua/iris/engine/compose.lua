local M = {}

local ok, _ = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local color = require('iris.color')
local graph_module = require('iris.engine.graph')

---Channels an effect chain applies to, when the base group carries them.
local CHANNELS = { 'fg', 'bg', 'sp' }

---Black, the stand-in for "there is nothing here". A transparent cell has no
---colour to transform or fade from, and an effect needs something to work
---with, so transparency reads as black and carries a flag saying so. An effect
---is free to decline the cell instead.
local NOTHING = { r = 0, g = 0, b = 0 }

---The wirings a binding carries, in order. `graph` is the one-wiring spelling
---and `graphs` the several-wirings one; both exist because a single effect is
---the common case and should not have to be written as a list of one.
---@param binding table
---@return IrisNode[]
function M.graphs_of(binding)
  local node_is = require('iris.node').is
  local out = {}
  if binding.graph ~= nil and node_is(binding.graph) then
    out[#out + 1] = binding.graph
  end
  for _, wiring in ipairs(binding.graphs or {}) do
    if node_is(wiring) then
      out[#out + 1] = wiring
    end
  end
  return out
end

---One id per wiring, for layer keys. Not `tostring`: a node prints as its
---kind, so two different brightness wirings would share a key, and with it the
---namespace a window adapter paints.
local wiring_ids, next_wiring_id = setmetatable({}, { __mode = 'k' }), 0

---@param wiring table
---@return string
local function wiring_id(wiring)
  local id = wiring_ids[wiring]
  if id == nil then
    next_wiring_id = next_wiring_id + 1
    id = 'graph' .. next_wiring_id
    wiring_ids[wiring] = id
  end
  return id
end

---@param effects { binding: number, effect: IrisEffect, scope: table|nil }[]
---@return string
local function cache_key(effects)
  local parts = {}
  for _, e in ipairs(effects) do
    parts[#parts + 1] = e.effect.name
      .. vim.inspect(e.effect.params, { newline = '', indent = '' })
      .. vim.inspect(e.scope, { newline = '', indent = '' })
  end
  return table.concat(parts, '|')
end

---Whether a name is in a list, where an entry ending in `*` matches by prefix.
---That is what makes a whole family addressable: `@*` is every treesitter
---capture, `airline_*` is everything a statusline plugin publishes.
---@param list string[]
---@param name string
---@return boolean
local function listed(list, name)
  for _, pattern in ipairs(list) do
    if pattern == name then
      return true
    end
    local prefix = pattern:match('^(.*)%*$')
    if prefix ~= nil and vim.startswith(name, prefix) then
      return true
    end
  end
  return false
end

---What a binding limits its effects to. Nil when it limits nothing, which is
---the default and costs one comparison per call.
---@param binding IrisBinding
---@return table|nil
local function scope_of(binding)
  if binding.channels == nil and binding.groups == nil and binding.except == nil then
    return nil
  end
  local channels = nil
  if binding.channels ~= nil then
    channels = {}
    for _, channel in ipairs(binding.channels) do
      channels[channel] = true
    end
  end
  return { channels = channels, groups = binding.groups, except = binding.except }
end

---Whether an effect reaches this colour. A binding that names no scope reaches
---everything; this is what keeps a rainbow on the text from also cycling the
---visual selection, the matched bracket and every other group that happens to
---carry a background.
---@param scope table|nil
---@param group string|nil
---@param channel string|nil
---@return boolean
local function in_scope(scope, group, channel)
  if scope == nil then
    return true
  end
  if scope.channels ~= nil and channel ~= nil and not scope.channels[channel] then
    return false
  end
  if group ~= nil then
    if scope.groups ~= nil and not listed(scope.groups, group) then
      return false
    end
    if scope.except ~= nil and listed(scope.except, group) then
      return false
    end
  end
  return true
end

---@param rgb any
---@return boolean
local function is_rgb(rgb)
  return type(rgb) == 'table' and type(rgb.r) == 'number' and type(rgb.g) == 'number' and type(rgb.b) == 'number'
end

---Builds the colour layer for a matched binding set. The layer is the
---compatibility seam: adapters only ever see for_group/at, so the spatial
---engine slots in behind the same interface later.
---@param matched IrisBinding[]
---@param base fun(name: string): table|nil Base highlight definition lookup
---@param ctx IrisCtx
---@return IrisLayer
function M.layer(matched, base, ctx)
  local effects, fields, points, animated = {}, {}, {}, false
  -- A recolor effect is position-blind by contract, so on a spatial target the
  -- whole chain gives the same answer for every cell and is run once. A custom
  -- effect that does read position says so, and then it is run per cell.
  local positional = false
  local graphs, graph_keys, spatial_graph, flat_graph = {}, {}, false, false
  for bi, binding in ipairs(matched) do
    local scope = scope_of(binding)
    -- A binding may carry a wiring of nodes instead of, or as well as, a list
    -- of effects. Compiling is cached on the node, so this costs once per
    -- distinct wiring rather than once a frame.
    for _, wiring in ipairs(M.graphs_of(binding)) do
      local built_ok, compiled = pcall(graph_module.compile, wiring)
      if built_ok then
        graphs[#graphs + 1] =
          { binding = bi, compiled = compiled, scope = scope, node = wiring, origin = binding.origin or binding }
        graph_keys[#graph_keys + 1] = wiring_id(wiring) .. vim.inspect(scope, { newline = '', indent = '' })
        animated = animated or compiled.animated
        spatial_graph = spatial_graph or compiled.reads_position
        flat_graph = flat_graph or not compiled.reads_position
      else
        graph_keys[#graph_keys + 1] = 'broken'
      end
    end
    for _, effect in ipairs(binding.effects or {}) do
      local entry = { binding = bi, effect = effect, scope = scope }
      positional = positional or (effect.kind == 'recolor' and effect.positional == true)
      if effect.kind == 'recolor' then
        effects[#effects + 1] = entry
      elseif effect.kind == 'field' then
        fields[#fields + 1] = entry
      elseif effect.kind == 'point' then
        points[#points + 1] = entry
      end
      animated = animated or effect.animated == true
    end
  end

  ---@class IrisLayer
  ---@field key string Cache key derived from the effect specs
  ---@field animated boolean Whether any composed effect varies with `ctx.time`
  ---@field spatial boolean Whether any composed effect is position-driven
  ---@field recolor boolean Whether any composed effect consumes an existing colour
  ---@field answers table<string, boolean> Which per-cell queries can answer
  ---@field errors { binding: number, effect: string, message: string }[]
  local layer = {
    key = cache_key(effects) .. '#' .. cache_key(fields) .. '#' .. cache_key(points) .. '#' .. table.concat(
      graph_keys,
      '|'
    ),
    animated = animated,
    spatial = #fields > 0 or #points > 0 or spatial_graph,
    recolor = #effects > 0 or #graphs > 0,
    -- Which of the per-cell queries can produce anything at all. The painter
    -- asks all four every frame; this is what stops three of them walking
    -- every visible cell to be told nil.
    answers = {
      at = #fields > 0,
      point_at = #points > 0,
      graph_at = spatial_graph,
      recolor_at = #effects > 0 or flat_graph,
    },
    errors = {},
    _cache = {},
    _failed = {},
    _surface = {},
    _flat = {},
  }

  ---@param e { binding: number, effect: IrisEffect }
  ---@param call_ok boolean
  ---@param out any
  local function record_failure(e, call_ok, out)
    layer._failed[e.effect] = true
    layer.errors[#layer.errors + 1] = {
      binding = e.binding,
      effect = e.effect.name,
      message = call_ok and 'returned a non-colour value' or tostring(out),
    }
  end

  ---What sits under a cell before any effect touches it, per channel. This is
  ---`Normal`, because that is the only group whose colour is known without
  ---resolving every cell, which was measured at 104 ms a frame and ruled out.
  ---@param channel 'fg'|'bg'
  ---@return { color: IrisRgb, transparent: boolean }
  local function surface_of(channel)
    if layer._surface[channel] == nil then
      local def = base('Normal')
      local value = def ~= nil and def[channel] or nil
      layer._surface[channel] = type(value) == 'number' and { color = color.num_to_rgb(value), transparent = false }
        or { color = NOTHING, transparent = true }
    end
    return layer._surface[channel]
  end

  ---The sample a position-driven effect sees. `width` and `height` describe the
  ---painted region, kept for effects that want to know how much of the buffer
  ---is on screen; nothing built in scales by them any more, since a thin pane
  ---should not squash a pattern.
  ---@param row number
  ---@param col number
  ---@param channel 'fg'|'bg'
  ---@param under { color: IrisRgb, transparent: boolean }
  ---@return table
  local function spatial_sample(row, col, channel, under)
    local viewport = ctx.target and ctx.target.viewport or {}
    return {
      row = row,
      col = col,
      width = viewport.width or 1,
      height = viewport.height or 1,
      color = under.color,
      transparent = under.transparent,
      channel = channel,
    }
  end

  ---The context a graph is evaluated in. `probe` is mutable on purpose: a
  ---graph is run once per frame and its result is an accessor, so a caller
  ---that needs a different colour underneath (one highlight group after
  ---another) moves the probe and reads again, instead of paying for a fresh
  ---run per group. At 1200 groups across two channels that is the difference
  ---between one walk of the node list and 2400 of them.
  local probe = { color = NOTHING, transparent = true }
  local graph_ctx = nil

  ---@param age number 0..1 through a one-shot binding's life, 0 otherwise
  ---@return table
  local function graph_context(age)
    if graph_ctx == nil then
      local viewport = (ctx.target and ctx.target.viewport) or {}
      graph_ctx = {
        time = (ctx.time or 0) / 1000,
        width = viewport.width or 1,
        height = viewport.height or 1,
        top = viewport.topline or 1,
        bottom = viewport.botline or (viewport.topline or 1),
        rows = viewport.lines or { viewport.topline or 1 },
        probe = probe,
        under = function()
          return probe.color
        end,
      }
    end
    -- Age belongs to the binding, not the frame, so each graph gets its own
    -- view of the shared context rather than the last one setting it for all.
    return setmetatable({ age = age or 0 }, { __index = graph_ctx })
  end

  ---Every compiled graph, run once for this frame. A graph that fails to
  ---compile or run is dropped with its message recorded, exactly as a broken
  ---effect is: a bad wiring reports itself once and the rest keeps painting.
  local function graph_results()
    if layer._graphs == nil then
      layer._graphs = {}
      for _, g in ipairs(graphs) do
        local run_ok, result = pcall(graph_module.run, g.compiled, graph_context((ctx.ages or {})[g.origin]))
        if run_ok then
          layer._graphs[#layer._graphs + 1] = { result = result, entry = g }
        else
          layer.errors[#layer.errors + 1] = { binding = g.binding, effect = 'graph', message = tostring(result) }
        end
      end
    end
    return layer._graphs
  end

  ---Runs one colour through every graph that does not read position. Those are
  ---recolor chains by another name: they consume what is under and give back
  ---one colour, which is as true of a highlight group as of a cell.
  ---@param rgb IrisRgb
  ---@param transparent boolean
  ---@param group string|nil
  ---@param channel string
  ---@return IrisRgb
  local function graph_recolor(rgb, transparent, group, channel)
    for _, g in ipairs(graph_results()) do
      if not g.entry.compiled.reads_position and in_scope(g.entry.scope, group, channel) then
        probe.color, probe.transparent = rgb, transparent
        local out = g.result.at(1, 1)
        if is_rgb(out) then
          rgb = out
        end
      end
    end
    return rgb
  end

  ---Runs the chain over one colour. Failures are contained: a broken effect is
  ---recorded once and skipped, never thrown mid-paint.
  ---@param rgb IrisRgb
  ---@param sample table Everything but `color`, which this fills in
  ---@return IrisRgb
  local function run_chain(rgb, sample)
    for _, e in ipairs(effects) do
      if not layer._failed[e.effect] and in_scope(e.scope, sample.group, sample.channel) then
        sample.color = rgb
        local call_ok, out = pcall(e.effect.fn, sample, ctx)
        if call_ok and is_rgb(out) then
          rgb = out
        else
          record_failure(e, call_ok, out)
        end
      end
    end
    -- Graphs run after the effect chain, on whatever it produced. Both are
    -- recolor by nature and both are in the same binding order, so the only
    -- rule that matters is that one list sees the other's output rather than
    -- the two racing for the original colour.
    return graph_recolor(rgb, sample.transparent == true, sample.group, sample.channel)
  end

  ---What the recolor chain makes of the surface under a cell. Memoized per
  ---channel unless some effect reads position, which turns a chain over every
  ---cell of a pane into a chain over one.
  ---@param channel 'fg'|'bg'
  ---@param row number
  ---@param col number
  ---@return IrisRgb
  local function recolored(channel, row, col)
    local under = surface_of(channel)
    if #effects == 0 and not flat_graph then
      return under.color
    end
    if positional then
      return run_chain(under.color, spatial_sample(row, col, channel, under))
    end
    if layer._flat[channel] == nil then
      layer._flat[channel] = run_chain(under.color, spatial_sample(row, col, channel, under))
    end
    return layer._flat[channel]
  end

  ---@param name string
  ---@return table|nil def `nvim_set_hl`-ready, or nil for unknown groups
  function layer:for_group(name)
    if self._cache[name] ~= nil then
      return self._cache[name]
    end
    local def = base(name)
    if def == nil then
      return nil
    end
    if def.link == nil then
      for _, channel in ipairs(CHANNELS) do
        if type(def[channel]) == 'number' then
          def[channel] =
            color.rgb_to_num(run_chain(color.num_to_rgb(def[channel]), { group = name, channel = channel }))
        end
      end
    end
    self._cache[name] = def
    return def
  end

  ---Runs an arbitrary colour through the recolor chain, for consumers whose
  ---colours are not highlight groups: statusline palettes, and any adapter that
  ---owns its own pristine base rather than reading the shared snapshot.
  ---Called as `layer:transform_color(rgb, group, channel)`.
  ---@param rgb IrisRgb
  ---@param group string Name reported to effects through `sample.group`
  ---@param channel 'fg'|'bg'|'sp'
  ---@return IrisRgb
  function layer.transform_color(_, rgb, group, channel)
    return run_chain(rgb, { group = group, channel = channel })
  end

  ---Blends one position-driven effect list into a single colour. Field and
  ---point effects each produce colour independently, so they blend rather than
  ---chain: the first contributor seeds the accumulator and the rest composite
  ---onto it with their own mode and alpha. Failures are contained exactly as
  ---in the recolor chain, recorded once and skipped, never thrown per cell.
  ---@param list { binding: number, effect: IrisEffect }[]
  ---@param row number
  ---@param col number
  ---@param channel 'fg'|'bg'
  ---@return IrisRgb|nil
  local function run_blend(list, row, col, channel)
    local under = surface_of(channel)
    local sample = spatial_sample(row, col, channel, under)
    -- Recolor effects transform what is under the cell, and field and point
    -- effects then blend onto the result. Composing them the other way round
    -- would throw the recolor away wherever a field painted.
    sample.color = recolored(channel, row, col)
    local acc = nil
    for _, e in ipairs(list) do
      if not layer._failed[e.effect] and in_scope(e.scope, nil, channel) then
        local call_ok, out = pcall(e.effect.fn, sample, ctx)
        if call_ok and (out == nil or is_rgb(out)) then
          if out ~= nil then
            acc = acc == nil and out or color.blend(acc, out, e.effect.blend, e.effect.alpha)
          end
        else
          record_failure(e, call_ok, out)
        end
      end
    end
    return acc
  end

  ---Dense background query, driven by `field` effects. A layer with no field
  ---effects answers nil here by design. Defined with dot syntax and an ignored
  ---receiver to keep luacheck quiet, still called as `layer:at(row, col)`.
  ---@return IrisRgb|nil
  ---Blends every position-reading graph at one cell, onto whatever the recolor
  ---side made of the surface. A graph that declines the cell (its coverage
  ---fell below its cutoff) contributes nothing, which is what leaves a quiet
  ---field as the theme left it rather than washing it near-black.
  ---@param row number
  ---@param col number
  ---@param channel string
  ---@param acc IrisRgb|nil
  ---@return IrisRgb|nil
  local function graph_blend(row, col, channel, acc)
    for _, g in ipairs(graph_results()) do
      if g.entry.compiled.reads_position and in_scope(g.entry.scope, nil, channel) then
        local under = surface_of(channel)
        probe.color, probe.transparent = acc or recolored(channel, row, col), under.transparent
        local out = g.result.at(row, col)
        if is_rgb(out) then
          acc = out
        end
      end
    end
    return acc
  end

  function layer.at(_, row, col, channel)
    return #fields > 0 and run_blend(fields, row, col, channel or 'bg') or nil
  end

  ---What the position-reading wirings make of a cell, in the channel the
  ---target writes. Asked once per cell by the spatial adapters, rather than
  ---through `at` and `point_at` both: a wiring has one output, and which
  ---channel receives it is the target's business. That is the same rule that
  ---says a target decides which cells are touched, never which effects are
  ---allowed.
  ---@return IrisRgb|nil
  function layer.graph_at(_, row, col, channel)
    if not spatial_graph then
      return nil
    end
    return graph_blend(row, col, channel or 'bg', nil)
  end

  ---Sparse foreground query, driven by `point` effects. Nil means do not paint.
  ---Added beside `at` rather than widening it into a table, which would have
  ---broken both the layer contract and quantize.
  ---@return IrisRgb|nil
  function layer.point_at(_, row, col, channel)
    return #points > 0 and run_blend(points, row, col, channel or 'bg') or nil
  end

  ---Recolor query for a spatial target. A recolor effect consumes a colour, so
  ---on a spatial target it transforms what is already under the cell. That is
  ---what frees an effect from its target: the target decides which cells are
  ---touched and which channel is written, never which effects are allowed.
  ---
  ---Nil where the chain gave back what it was given. Painting a cell with
  ---exactly what is already under it costs an extmark and changes nothing, and
  ---on a transparent pane it would fill the hole with the black that only ever
  ---stood in for the absent colour.
  ---@return IrisRgb|nil
  function layer.recolor_at(_, row, col, channel)
    if #effects == 0 and not flat_graph then
      return nil
    end
    channel = channel or 'bg'
    local under = surface_of(channel)
    local out = recolored(channel, row, col)
    if out.r == under.color.r and out.g == under.color.g and out.b == under.color.b then
      return nil
    end
    return out
  end

  ---Whether anything under the cell exists to start from, per channel. A
  ---transparent surface is reported as such so an adapter can decline to paint
  ---rather than fill the hole with black.
  ---@param channel 'fg'|'bg'
  ---@return boolean
  function layer.transparent_surface(_, channel)
    return surface_of(channel or 'bg').transparent
  end

  return layer
end

return M
