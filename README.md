# iris.nvim

Composable visual effects for Neovim, applied to configurable targets under
configurable conditions. "Dim the pane that is out of focus" and "cycle a
rainbow through the cursor in insert mode" are the same mechanism with
different arguments.

The name: the aperture that controls light, and the Greek goddess of the
rainbow. Both halves of the plugin.

## Why it exists

The immediate need was proportional dimming of unfocused windows that survives
a transparent background. `tint.nvim` dims by a flat per-channel offset,
`r + amt, g + amt, b + amt`, which cannot deliver that. Measured against a real
configuration:

| Setting | `Normal` `#ffffff` | `Comment` `#808080` | `ColorColumn` bg `#333333` |
|---|---|---|---|
| `tint = -45` | `#d2d2d2` (too weak) | `#535353` | `#060606` |
| `tint = -70` | `#b9b9b9` | `#3a3a3a` | `#000000` |
| `tint = -95` | `#a0a0a0` | `#202020` (nearly gone) | `#000000` |
| multiplicative `0.5` | `#7f7f7f` | `#404040` | `#191919` |

A flat offset punishes already-dark colours and clamps backgrounds to pure
black before body text becomes satisfyingly dim, which on a transparent pane
reads as a solid hole in the wallpaper. **iris is multiplicative by default:** it
dims proportionally and never clamps.

iris also never invents a background. A group with no background keeps none, in
every namespace, so terminal transparency stays intact.

## Requirements

Neovim 0.10 or newer. No runtime dependencies.

## Install

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{ 'paulo-granthon/iris.nvim', opts = {} }
```

**iris ships no bindings.** Installing it changes nothing until you ask for
something; every effect, target and condition is yours to declare.

## Configuration

```lua
local fx = require('iris.fx')

require('iris').setup({
  enabled = true,
  fps = 30,       -- 0 disables animation; static effects still apply
  quantize = 64,  -- colour levels per effect, for spatial output

  pause_on_focus_lost = true, -- false keeps animating while Neovim is in the background
  unfocused_fps = nil,        -- a lower frame rate while unfocused, instead of pausing
  chrome_groups = nil,        -- override which groups `chrome` recolours

  bindings = {
    { when = 'unfocused', target = 'window', effects = { fx.brightness(0.5), fx.saturation(0.5) } },
  },
})
```

`bindings` is the entire configuration surface. Everything else is a global
knob. **List-valued fields replace wholesale rather than merging**, so a shorter
`bindings` list never inherits the tail of the default one.

## Bindings

One primitive: `{ when = <condition>, target = <target>, effects = { ... } }`,
plus an optional `priority` to override declaration order.

```lua
local fx = require('iris.fx')

-- Dim what is not focused.
{ when = 'unfocused', target = 'window', effects = { fx.brightness(0.5) } }

-- A wave across the whole pane, behind the text and past it.
{ when = 'always', target = 'background', effects = { fx.oceanic() } }

-- Or only in the empty space past end of line.
{ when = 'always', target = 'void', effects = { fx.oceanic() } }

-- Stars over the buffer text.
{ when = 'always', target = 'cells', effects = { fx.galaxy({ density = 0.05 }) } }

-- A dimmer statusline.
{ when = 'always', target = 'chrome', effects = { fx.brightness(0.7) } }

-- A rainbow cursor while inserting. min_saturation matters here: a white
-- cursor is a grey, and a grey has no hue to rotate.
{ when = 'mode:i', target = 'cursor', effects = { fx.rainbow({ speed = 1, min_saturation = 0.8 }) } }
```

Two bindings matching at once is normal, not a conflict. iris recomputes rather
than toggling, so matching converges: no drift, no double application, and
windows that existed before iris loaded are evaluated like any other.

## Targets

| Target | Mechanism | Expresses |
|---|---|---|
| `window` | highlight namespace per window | `recolor` |
| `background` | the whole pane, behind text and past it | `field` |
| `cells` | extmarks over buffer text | `field`, `point` |
| `void` | virtual text past end of line | `field`, `point` |
| `chrome` | statusline, tabline, winbar groups and segments | `recolor`, `field`, `point` |
| `cursor` | `guicursor` plus a named group | `recolor` |

A target that cannot express an effect refuses it with a clear error and
disables that binding, rather than failing silently or per frame.

`cursor` and `chrome` are global by nature: the cursor is singular, and under
`laststatus=3` there is one statusline for the whole editor.

## Effects

Effects are pure functions of a sample and an injected context. They come in
three kinds, and the kind decides how they compose.

**`recolor`** consumes an existing colour and is position-blind. These **chain**,
in declaration order.

| Effect | Parameters |
|---|---|
| `fx.brightness(factor)` | `factor` 0..2, multiplicative |
| `fx.saturation(factor)` | `factor` 0..2, toward the luma grey |
| `fx.temperature(shift)` | `shift` -1..1, cool to warm |
| `fx.hue(shift)` | rotate hue by `shift` degrees, positive or negative |
| `fx.toward({ ... })` | move a fraction of the way to a target: `{ hue = 120, amount = 0.5 }`, or `saturation`, `lightness`, `color = '#rrggbb'`. `amount` 0..1, default 0.5 |
| `fx.rainbow({ speed, strength, min_saturation })` | animated hue rotation. Keeps saturation and lightness, so it leaves greys alone unless you raise `min_saturation` |

**`field`** is dense and position-driven, and paints backgrounds. **`point`** is
sparse and position-driven, and paints foregrounds. Both **blend** rather than
chain, since each produces colour independently, and both accept `blend`
(`over`, `multiply`, `screen`, `add`) and `alpha`.

| Effect | Kind | Parameters |
|---|---|---|
| `fx.solar({ speed, scale, intensity })` | `field` | Drifting warm plasma, built from fractal noise |
| `fx.oceanic({ speed, frequency, intensity })` | `field` | Travelling wavefronts, bent and broken up by noise |
| `fx.galaxy({ speed, density, hue })` | `point` | A sparse starfield; stars hold still and twinkle |

### Speed

Every animated effect takes `speed`, in **cycles per second**. `1` is one full
cycle each second, `0.05` is a slow drift, `4` is frantic, and `0` freezes the
effect entirely and starts no timer. There is no upper bound; the sweet spot is
yours to find, and `:Iris tune` is the fastest way to find it.

Field effects are opaque by nature, so they are never on by default. Only the
proportional dim ships enabled.

### Custom effects

```lua
require('iris.fx').custom({
  kind = 'recolor',
  name = 'plaid',
  fn = function(sample, ctx)
    return sample.color
  end,
})
```

Custom effects share the shape of the built-ins, so there is no privileged
path. An effect that throws or returns garbage disables its own binding and
reports once, rather than corrupting the frame or spamming every tick.

Effects receive time through `ctx.time` and must never read a clock themselves.
That is what makes every animation deterministic and testable without a timer.

## Conditions

Built-ins: `focused`, `unfocused`, `always` (or `true`), `mode:<n|i|v|R|c>`,
`filetype:<ft>`, `floating`.

Combine them, or drop to a function:

```lua
local when = require('iris').when

when.all_of('focused', 'filetype:lua')
when.any_of('mode:i', 'mode:v')
when.not_('floating')

-- Escape hatch
{ when = function(state) return state.filetype ~= 'help' end, target = 'window', effects = { ... } }
```

iris derives its autocmd subscriptions from the conditions and targets actually
in use. Declare no `mode:` condition and `ModeChanged` is never subscribed.

## Commands

| Command | Effect |
|---|---|
| `:Iris enable` / `:Iris disable` / `:Iris toggle` | Master switch |
| `:Iris refresh` | Recompute every target |
| `:Iris inspect` | Matched bindings and resolved colours for the current window |
| `:Iris tune <effect>` | Adjust a parameter live, then print the config line to paste |
| `:Iris <target> <effect>(args), ...` | Apply effects to a target right now |
| `:Iris reset` | Drop everything applied that way |

### Trying effects out

`:Iris` runs a binding immediately without touching your config, written the
same way you would write the binding itself:

```vim
:Iris window brightness(0.3), saturation(0.4)
:Iris background oceanic(speed=0.3)
:Iris cursor rainbow(speed=2, min_saturation=0.8)
:Iris window toward(hue=120, amount=0.4)
:Iris cells galaxy
:Iris reset
```

A bare effect name uses a deliberately visible default. A single unnamed value
sets that effect's most interesting parameter (`factor`, `shift`, `speed` or
`density`); anything else is named. Target and effect names complete with
`<Tab>`.

**Applied effects stack**, which is the point: combining them is how you find a
look. `:Iris reset` unwinds the whole stack and returns the editor exactly to
where it started.

The Lua form takes exactly the shape a config binding takes, so what you try is
what you paste:

```lua
local iris, fx = require('iris'), require('iris.fx')

iris.apply({ target = 'window', effects = { fx.rainbow({ speed = 0.8 }) } })
iris.apply('cursor', { fx.rainbow() })   -- terser, same thing
iris.applied()                            -- what is currently applied
iris.reset()                              -- drop it all
```

Applied bindings default to `when = 'always'`, compose with your configured
ones rather than replacing them, and are dropped by `iris.reset()` or the next
`iris.setup()`.

### Animation while unfocused

By default animation pauses when Neovim loses focus, and always pauses during
macro record and replay and in operator-pending state. Set
`pause_on_focus_lost = false` to keep it running, or `unfocused_fps` to keep it
running more cheaply:

```lua
require('iris').setup({ pause_on_focus_lost = false, unfocused_fps = 5 })
```

`:Iris tune` is not a nicety. Choosing a dim strength by computing hex tables
and guessing is what motivated this plugin, and every effect with a numeric
parameter has that problem permanently. Arrows adjust, `Enter` accepts and
prints, `Esc` restores.

`iris.refresh()` is safe to call at any point in startup, including from a
`plugin/` script, because recomputation never depends on deferred
initialization having run.

## Statusline integrations

iris never writes `vim.o.statusline`; your statusline plugin owns it. Instead
iris transforms the palette that plugin already published, caching the pristine
copy so reapplying never compounds.

**vim-airline:**

```vim
let g:airline_theme = 'iris'
```

**lualine:**

```lua
require('lualine').setup({ options = { theme = require('iris.integrations.lualine').theme() } })
```

Both are inert when their plugin is absent.

## API

```lua
iris.setup(opts)      -- replace config, rewire, repaint
iris.extend(opts)     -- merge into config, rewire, repaint
iris.enable() / iris.disable() / iris.toggle()
iris.refresh()        -- recompute all targets; idempotent, startup-safe
iris.inspect(target?) -- matched bindings and resolved colours
iris.apply(spec)      -- apply a binding now; also apply(target, effects)
iris.applied()        -- bindings currently applied that way
iris.reset()          -- drop them
iris.chrome_layer()   -- layer for statusline integrations, or nil
iris.when             -- all_of, any_of, not_
```

## Not goals

iris is not a colorscheme. It transforms whatever colours are already loaded,
and it depends on no colorscheme, `hyper.nvim` included.

iris does not own the command line. Highlighting it would mean reimplementing
rendering, wildmenu, and incsearch display, and colliding head-on with
`noice.nvim`. That cost is an order of magnitude out of line with every other
target, so it is deferred indefinitely.

Overlay-based dimming (`shade.nvim`'s approach) is also out: an overlay float is
a real window with a background, which destroys terminal transparency.

## License

See `LICENSE`.
