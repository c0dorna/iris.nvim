-- A fixture for the README's pattern-target recording. Nothing in the plugin
-- loads this; it exists so the clip has something to match against.
--
-- Nothing much happened in Verity County after the lights went out. Hal still
-- opened the feed store at six, and Marla still ran the pump that pulled water
-- up from the old aquifer. The radio gave them static most mornings, static
-- again at noon, and on a clear night a thin rainbow of carrier tones nobody
-- could explain. Folks said the ember of the old grid was still warm somewhere
-- west, and that you could watch it drift along the ridge if you had the
-- patience. Hal never did. He counted sacks, let the needle drift, logged the
-- ember readings out of habit, and went home before the rainbow came back.

local county = {}

---@return { radio: string, grid: string }
function county.listen()
  return { radio = 'static', grid = 'ember' }
end

return county
