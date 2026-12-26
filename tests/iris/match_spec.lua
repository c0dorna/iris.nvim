local matcher = require('iris.match')
local adapters = require('iris.adapters')
local config = require('iris.config')

describe('iris.match rules', function()
  it('reads a bare string as a rule that applies everywhere', function()
    local rule = matcher.rule('TODO')
    assert.equals('TODO', rule.pattern)
    assert.is_true(matcher.applies(rule, '/a/b.lua', 'lua'))
    assert.is_true(matcher.applies(rule, '', ''))
  end)

  it('refuses a rule with no pattern, rather than matching nothing quietly', function()
    assert.is_false(pcall(matcher.rule, {}))
    assert.is_false(pcall(matcher.rule, { pattern = 7 }))
  end)

  it('gates on extension and on filetype', function()
    local by_ext = { pattern = 'x', extensions = { 'lua', 'md' } }
    assert.is_true(matcher.applies(by_ext, '/a/b.lua', 'lua'))
    assert.is_true(matcher.applies(by_ext, '/a/b.md', 'markdown'))
    assert.is_false(matcher.applies(by_ext, '/a/b.py', 'python'))
    assert.is_false(matcher.applies(by_ext, '/a/noextension', ''))

    local by_ft = { pattern = 'x', filetypes = { 'markdown' } }
    assert.is_true(matcher.applies(by_ft, '/a/b.md', 'markdown'))
    assert.is_false(matcher.applies(by_ft, '/a/b.md', 'lua'))
  end)
end)

describe('iris.match spans', function()
  local line = 'local static = 1 -- static and STATIC, restatic'

  it('finds every occurrence, in order, as inclusive columns', function()
    local spans = matcher.spans(line, { pattern = 'static' })
    assert.equals(3, #spans)
    assert.equals('static', line:sub(spans[1][1], spans[1][2]))
    assert.is_true(spans[1][1] < spans[2][1] and spans[2][1] < spans[3][1])
  end)

  it('respects a whole-word pattern', function()
    assert.equals(2, #matcher.spans(line, { pattern = '%f[%w]static%f[%W]' }))
  end)

  it('folds the line for ignore_case, and never the pattern', function()
    -- Lowercasing a Lua pattern would rewrite `%W` as `%w` and invert the
    -- class, so the pattern is left exactly as written.
    local rule = { pattern = '%f[%w]static%f[%W]', ignore_case = true }
    assert.equals(3, #matcher.spans(line, rule))
  end)

  it('steps past a pattern that can match nothing instead of spinning', function()
    -- `%s*` matches the empty string at every position. Without a step the
    -- loop would never advance and the frame would never end.
    assert.is_true(#matcher.spans(line, { pattern = '%s*' }) > 0)
  end)

  it('scans only as far as the pane can show', function()
    -- A line is as long as the file makes it. A minified one can be
    -- megabytes, and scanning all of it every frame, for cells nobody can
    -- see, is the same unbounded-work trap as walking a fold's whole range.
    local long = string.rep('x', 200000) .. 'needle'
    assert.equals(0, #matcher.spans(long, { pattern = 'needle' }, 120))
    assert.equals(1, #matcher.spans(long, { pattern = 'needle' }))
  end)

  it('clips a span that starts on screen and runs off it', function()
    local spans = matcher.spans('ab ' .. string.rep('z', 50), { pattern = 'z+' }, 10)
    assert.equals(1, #spans)
    assert.equals(4, spans[1][1])
    assert.equals(10, spans[1][2], 'never reports a column past the bound')
  end)

  it('survives a pattern Lua cannot compile', function()
    assert.same({}, matcher.spans(line, { pattern = '%f' }))
  end)

  it('gives nothing for an empty line', function()
    assert.same({}, matcher.spans('', { pattern = 'x' }))
    assert.is_nil(matcher.columns('', { pattern = 'x' }))
  end)

  it('turns spans into a column lookup the painter can ask per cell', function()
    local cols = matcher.columns('a word here', { pattern = 'word' })
    assert.is_true(cols[3] and cols[6])
    assert.is_nil(cols[2])
    assert.is_nil(cols[7])
  end)
end)

describe('iris pattern targets', function()
  after_each(function()
    config.setup({})
  end)

  it('names a target per configured pattern, beside the group sets', function()
    config.setup({ patterns = { todo = 'TODO', note = 'NOTE' } })
    local kinds = adapters.kinds()
    assert.is_true(vim.tbl_contains(kinds, 'match:todo'))
    assert.is_true(vim.tbl_contains(kinds, 'match:note'))
    assert.is_true(vim.tbl_contains(kinds, 'group:chrome'), 'group sets still listed')
  end)

  it('ships none, since what is worth highlighting is the user to decide', function()
    config.setup({})
    for _, kind in ipairs(adapters.kinds()) do
      assert.is_nil(matcher.key_of(kind), kind .. ' should not ship')
    end
  end)

  it('resolves every key to one adapter, as the group sets do', function()
    config.setup({ patterns = { todo = 'TODO' } })
    assert.equals(adapters.get('match:todo'), adapters.get('match:anything'))
    assert.same({ recolor = true, spatial = true }, adapters.get('match:todo').capabilities())
  end)

  it('takes every effect kind, since a target decides cells and not effects', function()
    config.setup({ patterns = { todo = 'TODO' } })
    for _, kind in ipairs({ 'recolor', 'field', 'point' }) do
      assert.is_true(adapters.accepts('match:todo', kind), kind .. ' should be accepted')
    end
  end)
end)
