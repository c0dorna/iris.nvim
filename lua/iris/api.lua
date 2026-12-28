local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local config = require('iris.config')
local const = require('iris.const.error')
local events = require('iris.const.events')
local resolve = require('iris.engine.resolve')
local compose = require('iris.engine.compose')
local graph_module = require('iris.engine.graph')
local adapters = require('iris.adapters')
local scheduler = require('iris.scheduler')
local state = require('iris.state')

---Targets that already reported an adapter failure this session, so a broken
---adapter complains once instead of on every event.
---@type table<string, boolean>
local reported_targets = {}

---Coalesces bursts of events into one refresh per event-loop tick.
local refresh_scheduled = false

---@param target IrisTarget
---@return string
local function target_id(target)
  return target.kind .. ':' .. target.win
end

---Base-definition lookup for compose. Deep-copies out of the shared snapshot:
---for_group writes channels in place, and the snapshot must stay pristine.
---@param name string
---@return table|nil
local function base_lookup(name)
  local def = state.hl_snapshot()[name]
  return def and vim.deepcopy(def) or nil
end

---Disables bindings whose effects failed inside compose and reports each once.
---@param layer IrisLayer
---@param matched IrisBinding[]
local function contain_effect_failures(layer, matched)
  for _, failure in ipairs(layer.errors) do
    local piece = matched[failure.binding]
    local binding = piece and (piece.origin or piece)
    if binding and not binding.disabled then
      binding.disabled = true
      error_module.throw(
        error_module.new(
          const.code.INVALID_EFFECT,
          'effect `' .. failure.effect .. '` failed (' .. failure.message .. '); its binding is disabled'
        )
      )
    end
  end
end

---Bindings added at runtime through `apply`, for trying an effect out without
---editing a config file. They are ordinary bindings living in a separate list,
---so they resolve, compose, and clear through exactly the same path; nothing
---about them is a special case except that `setup` and `reset` drop them.
---@type IrisBinding[]
M.transient = {}

---When each one-shot binding last fired, keyed by the binding itself. Lives
---here rather than on the binding because a config binding is the user's
---table and iris does not write to it.
---@type table<table, { start: number }>
local lifetimes = {}

---When each one-shot binding started on `target`. Kept per window, so that a
---condition false on one window does not disarm the binding on another.
---@param target IrisTarget
---@return table
local function per_target(target)
  local id = target_id(target)
  lifetimes[id] = lifetimes[id] or {}
  return lifetimes[id]
end

---Config bindings followed by transient ones. Transient bindings come last so
---their recolor effects apply last, which is what reads as "on top" when you
---are trying something out over an existing binding.
---@return IrisBinding[]
local function all_bindings()
  if #M.transient == 0 then
    return config.options.bindings or {}
  end
  local out = vim.list_extend({}, config.options.bindings or {})
  return vim.list_extend(out, M.transient)
end

---Clears the `disabled` flag on every configured binding. A binding is
---disabled when one of its effects fails, which is right for that frame but
---wrong forever: without this a single bad frame silently kills a binding for
---the rest of the session and no amount of resetting brings it back.
local function revive_bindings()
  for _, binding in ipairs(config.options.bindings or {}) do
    binding.disabled = nil
  end
end

---Targets whose output lives in a buffer rather than in a window. Extmarks
---belong to the buffer, so these are painted once per buffer however many
---panes show it.
local BY_BUFFER = { background = true, cells = true, void = true }

---Splits a binding across the adapters that will realize its effects, so an
---effect is never refused for the target it was written against when some
---adapter can express it. Each piece keeps a reference to the binding it came
---from, so disabling one disables the original rather than a copy.
---@param binding IrisBinding
---@param kind string
---@param into table<string, IrisBinding[]>
---@return boolean ok False when an effect has nowhere at all to go
local function route_into(binding, kind, into)
  local split, split_graphs = {}, {}

  -- A wiring routes by whether it reads position: one that does needs
  -- somewhere with cells, one that does not is a recolor chain and goes
  -- wherever the binding pointed it.
  for _, wiring in ipairs(compose.graphs_of(binding)) do
    local built_ok, compiled = pcall(graph_module.compile, wiring)
    if not built_ok then
      error_module.throw(
        error_module.new(
          const.code.INVALID_EFFECT,
          ('%s: %s; binding disabled'):format(
            kind,
            tostring(type(compiled) == 'table' and compiled.message or compiled)
          )
        )
      )
      return false
    end
    local route_ok, route = pcall(adapters.route, kind, compiled.reads_position and 'field' or 'recolor')
    if not route_ok or route == nil then
      error_module.throw(
        error_module.new(
          const.code.INVALID_EFFECT,
          ('target `%s` cannot express a wiring that reads position; binding disabled'):format(kind)
        )
      )
      return false
    end
    split_graphs[route] = split_graphs[route] or {}
    table.insert(split_graphs[route], wiring)
  end

  for _, effect in ipairs(binding.effects or {}) do
    local route_ok, route = pcall(adapters.route, kind, effect.kind)
    if not route_ok or route == nil then
      error_module.throw(
        error_module.new(
          const.code.INVALID_EFFECT,
          ('target `%s` cannot express a %s effect (`%s`); binding disabled'):format(kind, effect.kind, effect.name)
        )
      )
      return false
    end
    split[route] = split[route] or {}
    table.insert(split[route], effect)
  end

  -- Scope travels with the piece. Without it a binding that said `fg` only
  -- would lose that the moment it was split across adapters.
  local function piece(route)
    return {
      when = binding.when,
      target = route,
      effects = split[route] or {},
      graphs = split_graphs[route],
      channels = binding.channels,
      groups = binding.groups,
      except = binding.except,
      priority = binding.priority,
      origin = binding,
    }
  end

  local routes = {}
  for route in pairs(split) do
    routes[route] = true
  end
  for route in pairs(split_graphs) do
    routes[route] = true
  end
  for route in pairs(routes) do
    into[route] = into[route] or {}
    table.insert(into[route], piece(route))
  end
  return true
end

---Recomputes every target from current state. Idempotent by construction:
---matching converges and adapters repaint the same namespaces. Reads only
---`config.options`, which is live from require time, so this is safe at any
---point in startup, before or without `setup()`.
function M.refresh()
  local enabled = config.options.enabled ~= false
  local animating = false
  local current = vim.api.nvim_get_current_win()

  ---Paints or unpaints one adapter for one target, containing any failure to
  ---that target and reporting it once rather than every frame.
  ---@param kind string
  ---@param target IrisTarget
  ---@param bindings IrisBinding[]|nil
  ---How far through its life each one-shot binding is, refilled per target.
  ---Declared before `realize` closes over it: declared after, the name inside
  ---`realize` is a global, every age reads as nil, and a burst never burns.
  local ages = {}

  local function realize(kind, target, bindings)
    local adapter_ok, adapter_or_err = pcall(adapters.get, kind)
    if not adapter_ok then
      return
    end
    local paint_ok, err = pcall(function()
      if bindings == nil then
        adapter_or_err.clear(target)
      else
        local layer =
          compose.layer(bindings, base_lookup, { time = scheduler.now(), phase = 0, target = target, ages = ages })
        adapter_or_err.realize(target, layer)
        animating = animating or layer.animated
        contain_effect_failures(layer, bindings)
      end
    end)
    if not paint_ok and not reported_targets[target_id(target)] then
      reported_targets[target_id(target)] = true
      error_module.throw(
        error_module.new(
          const.code.ADAPTER_FAILED,
          'adapter `' .. kind .. '` failed on ' .. target_id(target) .. ': ' .. tostring(err)
        )
      )
    end
  end

  -- One entry per buffer for the buffer-scoped adapters, decided before
  -- anything is painted. Two panes on one buffer share their extmarks, so
  -- letting each pane paint in turn meant the last one to be visited silently
  -- decided what the other showed.
  local per_buffer = {}

  for _, base_target in ipairs(state.window_targets()) do
    ages = {}
    local matched = enabled
        and resolve.resolve(all_bindings(), state.target_state(base_target), {
          now = scheduler.now(),
          -- one memory per window: a one-shot that fires on focus starts and ends
          -- on each window by itself
          memory = per_target(base_target),
          ages = ages,
        })
      or {}

    -- A binding is realized by whichever adapter can express each of its
    -- effects, and any kind that stops matching gets cleared, so removing a
    -- binding removes its paint.
    local by_kind = {}
    for _, binding in ipairs(matched) do
      if not route_into(binding, binding.target or 'window', by_kind) then
        binding.disabled = true
      end
    end

    for _, kind in ipairs(adapters.kinds()) do
      if BY_BUFFER[kind] then
        -- The pane with something to paint wins, then the focused one, so the
        -- choice is never down to window order. The region painted is still
        -- every pane's together, so whichever wins, none of them shows a seam.
        local slot = per_buffer[kind] or {}
        per_buffer[kind] = slot
        local held = slot[base_target.buf]
        local claim = (by_kind[kind] ~= nil and 2 or 0) + (base_target.win == current and 1 or 0)
        if held == nil or claim > held.claim then
          slot[base_target.buf] = {
            claim = claim,
            target = vim.tbl_extend(
              'force',
              vim.deepcopy(base_target),
              { kind = kind, viewport = base_target.coverage or base_target.viewport }
            ),
            bindings = by_kind[kind],
          }
        end
      else
        realize(kind, vim.tbl_extend('force', vim.deepcopy(base_target), { kind = kind }), by_kind[kind])
      end
    end
  end

  for kind, buffers in pairs(per_buffer) do
    for _, entry in pairs(buffers) do
      realize(kind, entry.target, entry.bindings)
    end
  end
  -- Idempotent by design, so calling it every refresh is the intended usage:
  -- it starts the timer the first frame an animated binding matches, retunes
  -- it when fps changes, and stops it as soon as nothing on screen animates.
  -- An unfocused editor can be given its own frame rate, for users who want
  -- animation to keep running in the background but cost less.
  local fps = config.options.fps
  if not state.editor_focused and config.options.unfocused_fps ~= nil then
    fps = config.options.unfocused_fps
  end
  scheduler.sync(animating, fps, M.refresh)
end

local function schedule_refresh()
  if refresh_scheduled then
    return
  end
  refresh_scheduled = true
  vim.schedule(function()
    refresh_scheduled = false
    M.refresh()
  end)
end

---(Re)creates the iris augroup from the conditions currently in use. The
---event set is derived, so a config with no mode: condition never subscribes
---ModeChanged.
local function wire()
  local group = vim.api.nvim_create_augroup('iris', { clear = true })
  local subscribed = {}
  for _, list in ipairs({ events.base, events.for_bindings(all_bindings()) }) do
    for _, event in ipairs(list) do
      subscribed[event] = true
    end
  end

  for event in pairs(subscribed) do
    vim.api.nvim_create_autocmd(event, {
      group = group,
      callback = function()
        if event == 'FocusGained' then
          state.editor_focused = true
        elseif event == 'FocusLost' then
          state.editor_focused = false
        elseif event == 'ColorScheme' then
          state.bump_generation()
        end
        schedule_refresh()
      end,
    })
  end
end

---@param options IrisConfig|nil
---@return IrisConfig
function M.setup(options)
  config.setup(options)
  -- `setup` replaces the configuration wholesale, so leaving ad-hoc bindings
  -- behind would make a fresh setup silently inherit them.
  M.transient = {}
  adapters.cleanup_all()
  wire()
  M.refresh()
  return config.options
end

---@param options IrisConfig|nil
---@return IrisConfig
function M.extend(options)
  config.extend(options)
  wire()
  M.refresh()
  return config.options
end

---Applies a binding right now, without editing a config file. Takes the same
---shape as a config binding, so what you try here is what you paste there:
---
---```lua
---iris.apply({ target = 'window', effects = { fx.rainbow() } })
---iris.apply('cursor', { fx.rainbow({ period = 800 }) })  -- terser, same thing
---```
---
---Defaults `when` to `'always'`, since the point is to see it immediately. Pass
---`when` explicitly for anything else. Clear with `reset`.
---@param spec IrisBinding|string A binding, or a target kind when using the two-argument form
---@param effects? IrisEffect[] Effects, when the first argument is a target kind
---@return IrisBinding|nil binding The binding that was added, or nil when rejected
function M.apply(spec, effects)
  if type(spec) == 'string' then
    spec = { target = spec, effects = effects }
  end

  if type(spec) ~= 'table' or type(spec.target) ~= 'string' then
    error_module.throw(error_module.new(const.code.INVALID_TARGET, 'apply: needs a target kind, e.g. `window`'))
    return nil
  end
  -- A caller hands over pieces; which of them are wirings and which are
  -- effect objects is iris's problem, not theirs. This is what lets
  -- `apply('window', { n.brightness(0.3), n.saturation(0.4) })` read the way
  -- a list of effects used to, and compose in the order written.
  if type(spec.effects) == 'table' then
    local plain, lifted = {}, {}
    for _, piece in ipairs(spec.effects) do
      if require('iris.node').is(piece) then
        lifted[#lifted + 1] = piece
      else
        plain[#plain + 1] = piece
      end
    end
    if #lifted > 0 then
      spec = vim.tbl_extend('force', spec, {
        effects = plain,
        graphs = vim.list_extend(vim.list_extend({}, spec.graphs or {}), lifted),
      })
    end
  end

  local wirings = compose.graphs_of(spec)
  if #wirings == 0 and (type(spec.effects) ~= 'table' or #spec.effects == 0) then
    error_module.throw(
      error_module.new(const.code.INVALID_EFFECT, 'apply: needs a wiring of nodes, or a non-empty list of effects')
    )
    return nil
  end
  local adapter_ok = pcall(adapters.get, spec.target)
  if not adapter_ok then
    error_module.throw(
      error_module.new(
        const.code.INVALID_TARGET,
        ('apply: unknown target `%s`; known targets are %s'):format(spec.target, table.concat(adapters.kinds(), ', '))
      )
    )
    return nil
  end

  -- Refused here rather than on the next frame. A binding that can never
  -- paint would otherwise sit in the applied list reporting itself, and
  -- `:Iris reset` would be the only way to be rid of it.
  -- A wiring is routed by whether it reads position, which is the same
  -- question `kind` answers for an effect: one that does needs somewhere with
  -- cells, one that does not is a recolor chain and goes anywhere.
  for _, wiring in ipairs(wirings) do
    local built_ok, compiled = pcall(require('iris.engine.graph').compile, wiring)
    if not built_ok then
      error_module.throw(
        error_module.new(const.code.INVALID_EFFECT, 'apply: ' .. tostring(compiled.message or compiled))
      )
      return nil
    end
    local kind = compiled.reads_position and 'field' or 'recolor'
    local route_ok, route = pcall(adapters.route, spec.target, kind)
    if not route_ok or route == nil then
      error_module.throw(
        error_module.new(
          const.code.INVALID_EFFECT,
          ('apply: target `%s` cannot express a wiring that reads position'):format(spec.target)
        )
      )
      return nil
    end
  end

  for _, effect in ipairs(spec.effects or {}) do
    local route_ok, route = pcall(adapters.route, spec.target, effect.kind)
    if not route_ok or route == nil then
      error_module.throw(
        error_module.new(
          const.code.INVALID_EFFECT,
          ('apply: target `%s` cannot express a %s effect (`%s`)'):format(spec.target, effect.kind, effect.name)
        )
      )
      return nil
    end
  end

  local binding = {
    when = spec.when == nil and 'always' or spec.when,
    target = spec.target,
    effects = spec.effects,
    graph = spec.graph,
    graphs = spec.graphs,
    channels = spec.channels,
    groups = spec.groups,
    except = spec.except,
    priority = spec.priority,
  }
  M.transient[#M.transient + 1] = binding

  -- Rewired rather than only refreshed: a transient binding can introduce a
  -- condition or target whose events nothing else subscribed.
  wire()
  M.refresh()
  return binding
end

---The bindings currently added through `apply`, in application order.
---A function rather than the table itself, because `reset` replaces the list
---and a re-exported table would go stale on the first reset.
---@return IrisBinding[]
function M.applied()
  return M.transient
end

---Drops every binding added through `apply` and repaints. The configured
---bindings are untouched.
---@return number dropped How many transient bindings were removed
function M.reset()
  local dropped = #M.transient
  M.transient = {}
  -- Adapters publish highlight groups into the global namespace and cache
  -- painted namespaces. Clearing a target unpaints it but leaves both behind,
  -- and a leftover generated group is read back as part of the theme after the
  -- next colorscheme change. A reset has to hand all of that back.
  adapters.cleanup_all()
  revive_bindings()
  wire()
  M.refresh()
  return dropped
end

function M.enable()
  config.options.enabled = true
  M.refresh()
end

function M.disable()
  config.options.enabled = false
  M.refresh()
  adapters.cleanup_all()
end

function M.toggle()
  local flip = config.options.enabled ~= false and M.disable or M.enable
  flip()
end

---Matched bindings and resolved colours for a target, defaulting to the
---current window's.
---@param target IrisTarget|nil
---@return table
function M.inspect(target)
  if target == nil then
    local current = vim.api.nvim_get_current_win()
    for _, t in ipairs(state.window_targets()) do
      if t.win == current then
        target = t
        break
      end
    end
  end
  local matched = resolve.resolve(all_bindings(), state.target_state(target))
  local layer = compose.layer(matched, base_lookup, { time = 0, phase = 0, target = target })
  return {
    target = target,
    matched = matched,
    key = layer.key,
    samples = { Normal = layer:for_group('Normal'), Comment = layer:for_group('Comment') },
  }
end

---A chrome layer built from whatever chrome bindings currently match, for the
---statusline integrations, whose colours are not highlight groups and so cannot
---go through the adapter path. Nil when nothing targets chrome or iris is off,
---so an integration knows to leave the palette alone rather than transform it
---by an identity it has to guess at.
---@return IrisLayer|nil
function M.chrome_layer()
  if config.options.enabled == false then
    return nil
  end

  local base_target = state.window_targets()[1]
  if base_target == nil then
    return nil
  end

  local target = vim.tbl_extend('force', vim.deepcopy(base_target), { kind = 'chrome' })
  local matched = {}
  for _, binding in ipairs(resolve.resolve(all_bindings(), state.target_state(target))) do
    if (binding.target or 'window') == 'chrome' then
      matched[#matched + 1] = binding
    end
  end
  if #matched == 0 then
    return nil
  end

  return compose.layer(matched, base_lookup, { time = scheduler.now(), phase = 0, target = target })
end

---Condition combinators, re-exported so user configs never require engine
---modules directly.
M.when = { all_of = resolve.all_of, any_of = resolve.any_of, not_ = resolve.not_ }

return M
