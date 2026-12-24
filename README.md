# iris.nvim

Composable visual effects for Neovim, applied to configurable targets under
configurable conditions. "Dim the pane that is out of focus" and "cycle a
rainbow through the cursor in insert mode" are the same mechanism with
different arguments.

The name: the aperture that controls light, and the Greek goddess of the
rainbow. Both halves of the plugin.

## Examples

Six things iris does, each with the exact line that produced the recording.
Every clip is a real Neovim session: the frames come from Neovim's own render
output, so what you see is what it drew.

<details>
<summary><b>A rainbow through every group in the pane</b></summary>

![window rainbow](.github/assets/rainbow.gif)

```vim
:Iris window rainbow(speed=0.42)
```

One recolor chain applied to the `window` target, so every highlight group the
pane resolves rotates together and keeps its relationships: comments stay
dimmer than keywords, the statusline stays darker than the text. The rotation
is unbounded rather than wrapped, so there is no seam where the cycle restarts.

</details>

<details>
<summary><b>A wave field behind the text</b></summary>

![background oceanic](.github/assets/oceanic.gif)

```vim
:Iris background oceanic(speed=0.3, frequency=2.4, intensity=0.7)
```

`oceanic` is a field: it computes a coverage per cell and mixes from whatever
is underneath, rather than painting a colour over it. In the troughs it
contributes nothing and says so, so the calm parts keep the theme's own
background instead of being washed near-black. `frequency` is crests per 100
columns, so the swell keeps its size whatever shape the window is.

</details>

<details>
<summary><b>Stars in the space past the end of each line</b></summary>

![void galaxy](.github/assets/galaxy.gif)

```vim
:Iris void galaxy(density=0.12, speed=0.7)
```

`void` is every cell no character occupies. `galaxy` is a point effect: it
picks positions at random, fades each one up from whatever was there, fades it
back down, and lets it die before another is drawn somewhere else. `density`
is how many burn at once, not which cells are eligible; every position is a
candidate on every cycle.

</details>

<details>
<summary><b>The same stars, landing on the characters instead</b></summary>

![cells galaxy](.github/assets/cells.gif)

```vim
:Iris cells galaxy(density=0.1, speed=0.8)
```

Identical effect, different target. `cells` is every cell a character occupies,
and it writes the foreground rather than the background. A target decides which
cells are touched and which channel is written; it never decides which effects
are allowed.

</details>

<details>
<summary><b>Foregrounds only, and a named set of groups</b></summary>

![scoped rainbow](.github/assets/scope.gif)

```lua
local iris, fx = require('iris'), require('iris.fx')

iris.apply({ target = 'window', channels = { 'fg' },
  effects = { fx.rainbow({ speed = 0.5, min_saturation = 0.65 }) } })
iris.apply({ target = 'group:chrome',
  effects = { fx.rainbow({ speed = 0.5, min_saturation = 0.65 }) } })
```

`channels = { 'fg' }` leaves every background exactly as the theme left it, so
a transparent pane stays transparent while the text cycles. The second binding
targets `group:chrome`, a named set covering the statusline, tabline and
winbar, which is why those move with the text rather than against it.
`min_saturation` is what lets grey text take a hue at all: a grey has no hue to
rotate, so without it the greys would sit still.

</details>

<details>
<summary><b>An effect that only exists in insert mode</b></summary>

![insert mode condition](.github/assets/condition.gif)

```lua
local fx = require('iris.fx')

require('iris').setup({
  bindings = {
    { target = 'window', when = 'mode:i',
      effects = { fx.toward({ color = '#2a6b3f', amount = 0.45 }) } },
  },
})
```

A condition decides when a binding is live. `toward` pulls every colour a
fraction of the way to one target colour, which tints the whole pane without
flattening it. Nothing animates here, so no timer runs: the repaint happens on
the mode change and then stops.

</details>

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
{ 'c0dorna/iris.nvim', opts = {} }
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

  -- Named sets of highlight groups, each a target called `group:<key>`.
  -- An entry ending in `*` matches by prefix.
  groups = {
    chrome = { 'StatusLine', 'StatusLineNC', 'TabLine', 'TabLineFill', 'TabLineSel', 'WinBar', 'WinBarNC' },
    airline = { 'airline_*' },
    lualine = { 'lualine_*' },
  },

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
plus an optional `priority` to override declaration order, and `channels`,
`groups` and `except` to narrow what the effects reach.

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

-- Anything airline paints, half as saturated.
{ when = 'always', target = 'group:airline', effects = { fx.saturation(0.5) } }
```

### Narrowing what an effect reaches

A recolor effect transforms every channel of every group unless the binding
says otherwise, which is why an unscoped rainbow also cycles `Visual`,
`MatchParen` and `Search`.

```lua
-- Foregrounds only: backgrounds stay exactly as the theme left them.
{ when = 'focused', target = 'window', channels = { 'fg' }, effects = { fx.rainbow() } }

-- Only the treesitter captures, and never the cursor.
{ when = 'always', target = 'window', groups = { '@*' }, except = { 'Cursor' }, effects = { fx.hue(30) } }
```

An entry ending in `*` matches by prefix, so a whole family is addressable
without listing it and keeps working when a plugin invents groups at runtime.
Where `groups` and `except` disagree, `except` wins.

Two bindings matching at once is normal, not a conflict. iris recomputes rather
than toggling, so matching converges: no drift, no double application, and
windows that existed before iris loaded are evaluated like any other.

## Targets

**A target says which cells an effect touches and which channel it writes.** It
does not say which effects are welcome: every kind reaches every target that
has somewhere to put it.

| Target | Mechanism |
|---|---|
| `window` | highlight namespace per window |
| `background` | the whole pane, behind text and past it |
| `cells` | extmarks over buffer text |
| `void` | virtual text past end of line |
| `chrome` | statusline, tabline, winbar groups and segments |
| `cursor` | `guicursor` plus a named group |
| `group:<key>` | any named set of highlight groups |

A position-driven effect has no cells to go to in a highlight namespace, so one
bound to `window` paints the pane that window shows. `cursor` is the one target
with nowhere to send it, since the cursor is a single cell the editor draws
itself, and such a binding is refused with a clear error.

`cursor` and `chrome` are global by nature: the cursor is singular, and under
`laststatus=3` there is one statusline for the whole editor.

### Two panes on one buffer

Extmarks belong to the buffer, not to a window, so a buffer open in two splits
is painted **once, over every line either pane shows**. Neither shows the effect
stopping partway down, and a pane nobody is looking at never decides what the
focused one shows.

The painted region is the lines the panes display, not the range they span: two
panes scrolled a thousand lines apart are two thin bands, and a closed fold
hides what is inside it rather than being painted line by line.

### Named group sets

`chrome` was once the only way to aim an effect at highlight groups rather than
at buffer text. Any set of groups can now be named and addressed:

```lua
require('iris').setup({
  groups = { diagnostics = { 'Diagnostic*' } },
  bindings = {
    { when = 'always', target = 'group:diagnostics', effects = { fx.saturation(0.6) } },
  },
})
```

Each set transforms from a pristine copy of what it found, so no number of
frames compounds, and a set that stops matching is put back exactly as it was.
`airline` and `lualine` ship because a statusline plugin paints its own groups:
aim `chrome` at Neovim's alone and it looks like it does nothing to anyone
running one.

## Effects

Effects are pure functions of a sample and an injected context. They come in
three kinds, and the kind decides how they compose.

**`recolor`** consumes a colour and gives one back. These **chain**, in
declaration order. On a highlight group that colour is the group's; on a
spatial target it is whatever is under the cell, so `fx.toward` works on a
pane as readily as on a theme.

| Effect | Parameters |
|---|---|
| `fx.brightness(factor)` | `factor` 0..2, multiplicative |
| `fx.saturation(factor)` | `factor` 0..2, toward the luma grey |
| `fx.temperature(shift)` | `shift` -1..1, cool to warm |
| `fx.hue(shift)` | rotate hue by `shift` degrees, positive or negative |
| `fx.toward({ ... })` | move a fraction of the way to a target: `{ hue = 120, amount = 0.5 }`, or `saturation`, `lightness`, `color = '#rrggbb'`. `amount` 0..1, default 0.5 |
| `fx.rainbow({ speed, strength, min_saturation })` | animated hue rotation. Keeps saturation and lightness, so it leaves greys alone unless you raise `min_saturation` |

**`field`** is dense and position-driven, **`point`** sparse and
position-driven. Both **blend** rather than chain, since each produces colour
independently, and both accept `blend` (`over`, `multiply`, `screen`, `add`),
`alpha` and `transparent`. Recolor runs first and these blend onto the result,
so combining them keeps both.

| Effect | Kind | Parameters |
|---|---|---|
| `fx.solar({ speed, scale, intensity })` | `field` | Drifting warm plasma from fractal noise. `scale` is pattern units per 100 columns |
| `fx.oceanic({ speed, frequency, intensity })` | `field` | Travelling wavefronts, bent and broken up by noise. `frequency` is crests per 100 columns |
| `fx.galaxy({ speed, density, hue })` | `point` | A starfield that lives and dies: a cell is drawn, fades up, fades down, goes out, and another is drawn |

Patterns are sized in cells, not in fractions of the window, so a pane that is
thin on one axis does not squash them.

### Transparency

`sample.color` is always what is already there, and `sample.transparent` says
when nothing is. A transparent cell has no colour to transform or fade from, so
it reads as black, because an effect needs something to work with; the flag is
there so an effect can tell the difference.

Every position-driven effect takes `transparent`, default `true`:

```lua
{ when = 'always', target = 'void', effects = { fx.galaxy({ transparent = false }) } }
```

An effect also **declines a cell it has nothing to contribute to**, and the cell
is left exactly as it was found. That is what keeps a sparse effect sparse, and
what stops a quiet field from laying near-black over a transparent pane. iris
never invents a background.

One consequence is worth knowing before it surprises you: **black has no hue and
no lightness to scale.** On a pane the terminal shows through, `fx.hue`,
`fx.brightness` and `fx.toward({ hue = ... })` have nothing to work on and
correctly paint nothing. Reach for `fx.toward({ lightness = 0.3 })` or
`fx.toward({ color = '#2a6b3f' })`, which give black somewhere to go.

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
:Iris group:airline saturation(0.5)
:Iris void galaxy(density=0.08, transparent=false)
:Iris cells galaxy
:Iris reset
```

A bare effect name uses a deliberately visible default. A single unnamed value
sets that effect's most interesting parameter (`factor`, `shift`, `speed` or
`density`); anything else is named.

**Everything completes with `<Tab>`, at any point in the line:** targets and
subcommands first, then effects, then an effect's parameters from inside its
brackets, and the values of the parameters that take words rather than numbers.
A parameter half-written after a comma completes as readily as one right after
the bracket, so no parameter has to be looked up in the source.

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
