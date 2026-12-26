---Finding the text a pattern target paints.
---
---A pattern set is a named rule, addressed as `match:<key>`, so one word can
---carry one effect and another word a different one. Which files a rule
---applies to is part of the rule, because the same word rarely means the same
---thing in Lua and in Markdown.
---
---Everything here is pure: it takes a line and a rule and gives back spans.
---Nothing reads a buffer, an option or a clock, so the matching can be tested
---without an editor and the adapter stays the only impure part.
local M = {}

local ok, error_module = pcall(require, 'iris.error')
if not ok then
  return vim.api.nvim_echo({ { require('iris.const.error').import, 'ErrorMsg' } }, true, {})
end

local const = require('iris.const.error')

---@class IrisPatternRule
---@field pattern string A Lua pattern. `%f[%w]word%f[%W]` is the whole-word form
---@field extensions? string[] File extensions this applies to, without the dot
---@field filetypes? string[] Filetypes this applies to
---@field ignore_case? boolean Compares against a lowercased line. The pattern
---  itself is left alone and so must be written in lower case: lowercasing a
---  Lua pattern would turn `%W` into `%w` and quietly invert a class

---The set a target names, from `match:<key>`.
---@param kind string
---@return string|nil
function M.key_of(kind)
  return type(kind) == 'string' and kind:match('^match:(.+)$') or nil
end

---Reads a rule in either of the shapes a config may write it: a bare pattern
---string, or a table. A bare string applies everywhere, which is what someone
---trying one out expects.
---@param rule string|IrisPatternRule
---@return IrisPatternRule
function M.rule(rule)
  if type(rule) == 'string' then
    return { pattern = rule }
  end
  if type(rule) ~= 'table' or type(rule.pattern) ~= 'string' then
    error(error_module.new(const.code.INVALID_TARGET, 'match: a rule needs a `pattern` string'))
  end
  return rule
end

---Whether a rule applies to a file. A rule that names neither extensions nor
---filetypes applies to all of them.
---@param rule IrisPatternRule
---@param name string Buffer name, or an empty string
---@param filetype string
---@return boolean
function M.applies(rule, name, filetype)
  local wanted = rule.extensions
  if wanted ~= nil then
    local ext = (name or ''):match('%.([%w_]+)$')
    if ext == nil or not vim.tbl_contains(wanted, ext) then
      return false
    end
  end
  if rule.filetypes ~= nil and not vim.tbl_contains(rule.filetypes, filetype or '') then
    return false
  end
  return true
end

---Every span of `line` the rule matches, as inclusive one-based column pairs.
---
---Overlaps are impossible by construction: the search resumes past the end of
---each match, the way a reader would. An empty match would otherwise spin
---forever, so a rule that can match nothing is stepped past rather than
---rejected: `%s*` is a mistake, not a reason to break the frame.
---@param line string
---@param rule IrisPatternRule
---@param limit? number Last column worth matching; beyond it nothing is visible
---@return { [1]: number, [2]: number }[]
function M.spans(line, rule, limit)
  local spans = {}
  if line == nil or line == '' then
    return spans
  end
  -- A line is as long as the file makes it, and a minified one can be
  -- megabytes. Only what is on screen can be painted, so only that much is
  -- worth scanning: without this a single long line costs its whole length
  -- every frame, for cells nobody can see.
  if limit ~= nil and #line > limit then
    line = line:sub(1, limit)
  end
  -- Only the line is folded. Folding the pattern too would rewrite `%W` as
  -- `%w` and turn "not a word character" into its opposite.
  local haystack = rule.ignore_case and line:lower() or line
  local needle = rule.pattern
  local at = 1
  while at <= #haystack do
    local found_ok, from, to = pcall(string.find, haystack, needle, at)
    if not found_ok or from == nil then
      break
    end
    if limit ~= nil and from > limit then
      break
    end
    if to < from then
      at = from + 1
    else
      spans[#spans + 1] = { from, math.min(to, limit or to) }
      at = to + 1
    end
  end
  return spans
end

---A lookup from column to true for every column a rule covers on this line.
---The painter asks per column, so a set beats a list it would have to scan.
---@param line string
---@param rule IrisPatternRule
---@param limit? number Last column worth matching
---@return table<number, boolean>|nil nil when nothing matched
function M.columns(line, rule, limit)
  local found = M.spans(line, rule, limit)
  if #found == 0 then
    return nil
  end
  local cols = {}
  for _, span in ipairs(found) do
    for col = span[1], span[2] do
      cols[col] = true
    end
  end
  return cols
end

return M
