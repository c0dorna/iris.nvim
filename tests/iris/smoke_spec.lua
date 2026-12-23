describe('harness', function()
  it('runs specs headlessly', function()
    assert.is_true(true)
  end)

  it('exposes the repo on runtimepath', function()
    assert.is_true(vim.tbl_contains(vim.opt.runtimepath:get(), vim.fn.getcwd()))
  end)
end)
