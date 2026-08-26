---@class IrisRgb
---@field r number Red channel, 0..255
---@field g number Green channel, 0..255
---@field b number Blue channel, 0..255

---@class IrisSample What an effect gets to look at. Recolor effects consume
---`color`; field and point effects consume `row`/`col`.
---@field color? IrisRgb Present for recolor effects
---@field group? string Highlight group the colour came from
---@field channel? 'fg'|'bg'|'sp' Which channel is being transformed
---@field row? number Spatial effects only
---@field col? number Spatial effects only

---@class IrisCtx Per-frame context. `time` is always injected by the caller,
---never read from a clock inside an effect.
---@field time number Milliseconds since the animation epoch; 0 for static frames
---@field phase number Normalized 0..1 position in the effect period; 0 for static
---@field target IrisTarget|nil The target being painted

---@class IrisEffectMeta Tuning metadata for `:Iris tune`.
---@field min number
---@field max number
---@field step number

---@class IrisEffect Inspectable effect spec. Constructors return these; the
---`fn` is pure and the rest of the table is printable, diffable, and usable
---as a cache key.
---@field kind 'recolor'|'field'|'point'
---@field name string
---@field animated? boolean Whether output varies with `ctx.time`; drives the scheduler
---@field blend? 'over'|'multiply'|'screen'|'add' How a field or point effect composites; default `over`
---@field alpha? number Blend strength 0..1 for a field or point effect; default 1
---@field params table<string, number>
---@field meta? table<string, IrisEffectMeta> Per-param tuning metadata
---@field fn fun(sample: IrisSample, ctx: IrisCtx): IrisRgb|nil
