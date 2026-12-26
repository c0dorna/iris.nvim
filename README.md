# <img src=".github/assets/iris.png" height="120" align="center" alt=""> iris.nvim

Composable visual effects for Neovim, applied to configurable targets under
configurable conditions. "Dim the pane that is out of focus" and "cycle a
rainbow through the cursor in insert mode" are the same mechanism with
different arguments.

The name: the aperture that controls light, and the Greek goddess of the
rainbow. Both halves of the plugin.

## Examples

Seven things iris does, each with the exact code that produced the recording.
Every clip is a real Neovim session: the frames come from Neovim's own render
output, so what you see is what it drew. No two show the same mechanism.

<details>
<summary><b>Dim the pane you are not in</b></summary>

![unfocused dimming](.github/assets/dim.gif)

```lua
local n = require('iris.node')

require('iris').setup({
  bindings = {
    { when = 'unfocused', target = 'window',
      graph = n.brightness({ factor = 0.45, color = n.saturation({ factor = 0.6 }) }) },
  },
})
```

The effect iris was written for, following the cursor between two panes. Two
pieces chained, saturation first and brightness over what it produced. Both
scale rather than subtract, which is why the dimmed pane keeps its
relationships instead of crushing toward black, and why a transparent
background stays transparent rather than turning into a hole in the
wallpaper.

</details>

<details>
<summary><b>A rainbow through every group in the pane</b></summary>

![window rainbow](.github/assets/rainbow.gif)

```vim
:Iris window rainbow(speed=0.42)
```

The same kind of chain, animated: a hue shift driven by the clock. Every
highlight group the pane resolves rotates together and keeps its relationships,
so comments stay dimmer than keywords. The clock is left unbounded rather than
wrapped, which is what keeps the cycle from showing a seam once a turn.

</details>

<details>
<summary><b>A speckle you can still read through</b></summary>

![background speckle](.github/assets/speckle.gif)

```lua
local iris, n, r = require('iris'), require('iris.node'), require('iris.recipes')

iris.apply({ target = 'background', graph = r.galaxy({
  density = n.math({
    a = n.wave({ frequency = 0, speed = 1 / 2.4 }),
    b = 0.9,
    op = 'mul',
  }),
  color = '#3f4a5c',
}) })
```

Not an effect iris has; a wiring it knows, of `scatter` into `shape` into
`colorize`. Points are born somewhere, burn, die and are drawn again
elsewhere, so no cell stays lit. A colour near the pane's own background is
what keeps it from fighting the text.

How many burn at once is itself wired here rather than set. A wave of zero
frequency is the same at every cell, so it is a pure oscillator in time, and
feeding it to `density` makes the field breathe: almost empty, almost full,
almost empty again. `:Iris background galaxy(density=0.05)` is the same look
held still.

</details>

<details>
<summary><b>The same wiring, writing the other channel</b></summary>

![cells speckle](.github/assets/cells.gif)

```vim
:Iris cells galaxy(density=0.5, speed=0.8, color='#ffd27a')
```

Identical wiring, one word different. `cells` is every cell a character
occupies and it writes the foreground, so the characters light up instead of
the space behind them. A target decides which cells are touched and which
channel is written; it never decides which effects are allowed.

</details>

<details>
<summary><b>Wavefronts that bend</b></summary>

![background oceanic](.github/assets/oceanic.gif)

```vim
:Iris background oceanic(frequency=2.2, intensity=0.55, speed=0.25, color='#2f3a4d')
```

A `wave` put through `warp`, displaced by noise so the fronts bend and break
instead of marching as clean stripes. In the troughs it contributes nothing
and says so, so the calm parts keep the theme's own background rather than a
near-black wash. `frequency` is crests per 100 columns, so the swell keeps its
size whatever shape the window is.

</details>

<details>
<summary><b>Only the comments</b></summary>

![scoped to comments](.github/assets/comments.gif)

```lua
local iris, n = require('iris'), require('iris.node')

iris.apply({
  target = 'window',
  groups = { 'Comment', '@comment*' },
  graph = n.toward({
    to = '#5dffb1',
    amount = n.wave({ axis = 'x', frequency = 0, speed = 0.35 }),
  }),
})
```

Scope: one kind of thing moves and nothing else does, not the code, not the
background, not the statusline. An entry ending in `*` matches by prefix, so a
whole family of treesitter captures is addressable without listing it.

A wave of zero frequency is the same at every cell, which makes it a pure
oscillator in time rather than a pattern in space. That matters: a wiring that
reads position has to be painted onto cells, and a cell belongs to no
highlight group, so `groups` would have nothing to match against.

</details>

<details>
<summary><b>Four words, four effects</b></summary>

![pattern targets](.github/assets/words.gif)

```lua
local n, r = require('iris.node'), require('iris.recipes')

local function word(w)
  return { pattern = '%f[%w]' .. w .. '%f[%W]', extensions = { 'lua' } }
end

require('iris').setup({
  patterns = {
    static = word('static'), rainbow = word('rainbow'),
    ember = word('ember'), drift = word('drift'),
  },
  bindings = {
    { when = 'always', target = 'match:static', graph = r.static({ amount = 0.9, speed = 11 }) },
    { when = 'always', target = 'match:rainbow', graph = r.rainbow({ speed = 0.6, min_saturation = 0.8 }) },
    { when = 'always', target = 'match:ember',
      graph = n.colorize({ of = n.noise({ scale = 26, speed = 1.4 }), color = '#ff7a2f' }) },
    { when = 'always', target = 'match:drift',
      graph = r.oceanic({ frequency = 9, speed = 0.9, intensity = 0.9, color = '#7fd4ff' }) },
  },
})
```

A target can be a piece of text rather than a place. Each named pattern is
addressable as `match:<key>`, so a different word carries a different effect:
television static on one, a hue cycle on another, a warm flicker on a third,
wavefronts crossing the fourth.

`extensions` and `filetypes` gate a rule, since the same word rarely means the
same thing in Lua as in Markdown. The pattern is an ordinary Lua pattern, and
`%f[%w]word%f[%W]` is the whole-word form; `ignore_case` folds the line and
deliberately not the pattern, because lowercasing one would rewrite `%W` as
`%w` and invert the class.

</details>

<details>
<summary><b>A burst that fires once and clears itself</b></summary>

![insert mode burst](.github/assets/burst.gif)

```lua
local n, r = require('iris.node'), require('iris.recipes')

require('iris').setup({
  bindings = {
    { when = 'mode:i', once = 1.0, target = 'background', graph = r.smoke() },
    { when = 'mode:i', target = 'window',
      graph = n.toward({ to = '#2f5f8a', amount = 0.16 }) },
  },
})
```

`once` makes a binding fire rather than hold: it runs for that many seconds
from the moment its condition becomes true and then stops, even though the
condition still does. It re-arms the next time the condition rises. Two
bindings on the same condition give you a burst that says something changed
and a quiet one that stays to say it is still true.

Everything in the smoke is driven by `since`, the binding's own age rather
than the clock: the noise is read from further up as the burst runs, which is
what makes it climb, and the coverage swells and clears inside one life.

</details>

<details>
<summary><b>Rain, wired by hand</b></summary>

![hand-wired rain](.github/assets/wiring.gif)

```lua
local iris, n = require('iris'), require('iris.node')

iris.apply({ target = 'background', graph = n.colorize({
  of = n.curve({
    of = n.shape({
      at = n.loop({ of = n.scatter({ density = 0.0035, speed = 0.7 }),
                    times = 3, delay = 0.2, decay = 0.55 }),
      kind = 'ring', thickness = 0.28,
      radius = n.envelope({ from = 0.5, to = 5.5, shape = 'ease_out' }),
      fade = n.envelope({ from = 0.9, to = 0 }),
    }),
    to = 0.5,
  }),
  color = '#9fd8ff',
}) })
```

No recipe, just the vocabulary. Drops land at random, each one echoed behind
itself three times by `loop`, and every echo drawn as a ring that grows and
fades on its own age. `curve` caps how far the colour may travel from what is
underneath, which is the difference between light on the text and a block of
paint over it.

Change `kind` to `dot` and drop the `loop` and it is a starfield. Swap
`scatter` for a `threshold` over `noise` and the same rings land on the
structure of the noise instead of at random.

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
    { when = 'unfocused', target = 'window', graph = n.brightness({ factor = 0.5, color = n.saturation({ factor = 0.5 }) }) },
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
{ when = 'unfocused', target = 'window', graph = n.brightness({ factor = 0.5 }) }

-- A wave across the whole pane, behind the text and past it.
{ when = 'always', target = 'background', graph = r.oceanic() }

-- Or only in the empty space past end of line.
{ when = 'always', target = 'void', graph = r.oceanic() }

-- Stars over the buffer text.
{ when = 'always', target = 'cells', graph = r.galaxy({ density = 0.05 }) }

-- A dimmer statusline.
{ when = 'always', target = 'chrome', graph = n.brightness({ factor = 0.7 }) }

-- A rainbow cursor while inserting. min_saturation matters here: a white
-- cursor is a grey, and a grey has no hue to rotate.
{ when = 'mode:i', target = 'cursor', graph = r.rainbow({ speed = 1, min_saturation = 0.8 }) }

-- Anything airline paints, half as saturated.
{ when = 'always', target = 'group:airline', graph = n.saturation({ factor = 0.5 }) }
```

### Narrowing what an effect reaches

A recolor effect transforms every channel of every group unless the binding
says otherwise, which is why an unscoped rainbow also cycles `Visual`,
`MatchParen` and `Search`.

```lua
-- Foregrounds only: backgrounds stay exactly as the theme left them.
{ when = 'focused', target = 'window', channels = { 'fg' }, graph = r.rainbow() }

-- Only the treesitter captures, and never the cursor.
{ when = 'always', target = 'window', groups = { '@*' }, except = { 'Cursor' }, graph = n.hue({ shift = 30 }) }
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

### Pattern targets

**A target can be a piece of text rather than a place.** A named pattern is
addressable as `match:<key>`, so one word can carry one effect and another
word a different one:

```lua
require('iris').setup({
  patterns = {
    todo = { pattern = '%f[%w]TODO%f[%W]', extensions = { 'lua', 'md' } },
    url = { pattern = 'https?://%S+' },
  },
  bindings = {
    { when = 'always', target = 'match:todo', graph = require('iris.recipes').rainbow({ speed = 0.4 }) },
  },
})
```

The pattern is an ordinary Lua pattern. `%f[%w]word%f[%W]` is the whole-word
form. A rule may be written as a bare string when it applies everywhere.

`extensions` and `filetypes` narrow where a rule speaks, because the same word
rarely means the same thing in two languages. `ignore_case` folds the line and
deliberately not the pattern: lowercasing a Lua pattern would rewrite `%W` as
`%w` and quietly invert the class, so write the pattern in lower case when you
use it.

Matches never overlap: the search resumes past the end of each one, the way a
reader would. A pattern that can match the empty string is stepped past rather
than refused, so a stray `%s*` costs you a frame's work and not the editor.

iris ships no patterns. What is worth highlighting is not its call.

### Named group sets

`chrome` was once the only way to aim an effect at highlight groups rather than
at buffer text. Any set of groups can now be named and addressed:

```lua
require('iris').setup({
  groups = { diagnostics = { 'Diagnostic*' } },
  bindings = {
    { when = 'always', target = 'group:diagnostics', graph = n.saturation({ factor = 0.6 }) },
  },
})
```

Each set transforms from a pristine copy of what it found, so no number of
frames compounds, and a set that stops matching is put back exactly as it was.
`airline` and `lualine` ship because a statusline plugin paints its own groups:
aim `chrome` at Neovim's alone and it looks like it does nothing to anyone
running one.

## Effects

**There are no built-in effects.** There used to be a catalogue here; it is
gone, and what replaced it is the vocabulary in the next section. A look is
wired from pieces, and the looks that used to ship are in `iris.recipes`,
rebuilt from those same public pieces with nothing privileged about them.

What survives is the seam another plugin builds against. `fx.custom` wraps your
own function into the effect object iris composes, alongside any wiring:

```lua
local fx = require('iris.fx')

local plaid = fx.custom({
  kind = 'recolor',            -- or 'field' (dense) or 'point' (sparse)
  name = 'plaid',
  animated = true,             -- whether it varies with ctx.time
  positional = true,           -- a recolor effect that reads row or col must say so
  blend = 'screen',            -- field and point only: over, multiply, screen, add
  alpha = 0.4,
  fn = function(sample, ctx)
    -- sample: color, row, col, width, height, transparent, channel
    -- return a colour, or nil to leave the cell alone
  end,
})
```

Effects receive time through `ctx.time` and must never read a clock themselves.
That is what makes every animation deterministic and testable without a timer.
An effect that throws or returns garbage disables its own binding and reports
once, rather than corrupting the frame or spamming every tick.

A `recolor` effect is position blind by contract: on a spatial target the whole
chain gives the same answer for every cell and is run once, which took a flat
recolor on an 80x56 pane from 3.89 ms a frame to 2.10 ms. One that does read
position says so with `positional = true`, and then it is run per cell.

## Composing effects

**iris ships pieces, not effects.** A look is a wiring of small nodes, each
doing one thing, and wiring is nesting:

```lua
local n = require('iris.node')

require('iris').apply({
  target = 'background',
  graph = n.colorize({
    of = n.shape({
      at = n.loop({ of = n.scatter({ density = 0.003 }), times = 3, delay = 0.2 }),
      kind = 'ring',
      radius = n.envelope({ from = 0.4, to = 5, shape = 'ease_out' }),
      fade = n.envelope({ from = 0.9, to = 0 }),
    }),
    color = '#9fd8ff',
  }),
})
```

That is rain. Change `kind` to `dot` and drop the `loop` and it is a starfield.
Change `scatter` to `threshold` over a `noise` and the same shapes land on the
structure of the noise instead of at random. None of those needed new code.

### The pieces

| Family | Nodes |
|---|---|
| Sources | `noise`, `gradient`, `wave`, `time`, `cell`, `under`, `constant` |
| Fields | `curve`, `math`, `warp`, `envelope` |
| Points | `scatter`, `threshold`, `loop`, `shape`, `noise_at` |
| Colour | `colorize`, `mix`, `blend`, `hue`, `saturation`, `brightness`, `temperature`, `toward` |

### What travels along a wire

`number`, `color`, `field` (a scalar per cell), `points` (a sparse set of hits,
each carrying its own age), `paint` (what a binding must end in), and `fn`, for
the ports that take a function rather than a value.

A port that takes a field also takes a number, because a constant is a field
that ignores position. The reverse does not hold: a port asking for one value
for the whole frame will not accept one that varies per cell, since it would
quietly use whichever cell was read first.

An input may be a function where the node says so. `shape`'s `radius` and
`fade` are called with each hit's own age, which is how one ring grows while
another is already fading.

A wiring must end in a colour. Hand a field to `colorize` or `blend` first, or
iris says so by name rather than painting something surprising.

### Recipes

Common looks, each a wiring of the above and nothing more:

```lua
local r = require('iris.recipes')

r.galaxy({ density = 0.05, color = '#3f4a5c' })
r.oceanic({ frequency = 2.4, intensity = 0.7 })
r.solar({ scale = 2.2 })
r.rain({ density = 0.003 })
r.static({ amount = 0.25 })
r.glint({ speed = 0.3 })
r.rainbow({ speed = 0.5 })
r.dim({ factor = 0.6 })
```

They are examples as much as shortcuts: reading one shows which pieces make
that look, and copying its body is the intended way to make your own. Every one
is reachable from the command line too, where a bare value sets the parameter
you would expect:

```vim
:Iris background rain(0.004)
:Iris void static(amount=0.3)
:Iris window rainbow(speed=0.4), dim(0.7)
```

### Why this shape

A node graph costs nothing per frame that a hand-written effect did not. A
wiring is compiled once, not per frame: the tree is flattened into an
evaluation order, every wire type checked, and cycles caught, with a mismatch
reported once naming the node, the port and what it got.

Fields come in two kinds behind one accessor. Procedural ones (`noise`,
`gradient`, `wave`) are computed where they are read. Materialized ones
(`shape`, `loop`) are rasterized into a sparse table once per frame, because
asking every cell which hits are near it costs cells times hits: an 84x24 pane
with 200 hits is 400k distance checks a frame, against roughly 5,600 writes for
scattering the same scene, after which reading a cell is one lookup.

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

iris.apply({ target = 'window', graph = r.rainbow({ speed = 0.8 }) })
iris.apply('cursor', { r.rainbow() })   -- terser, same thing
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
