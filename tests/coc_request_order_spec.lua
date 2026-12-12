local line = require("bufferline")
local diagnostics = require("bufferline.diagnostics")
local opts = { diagnostics = "coc" }

describe("CoC diagnostic request ordering", function()
  local pending, original, initialized, buf, errors

  local function request()
    vim.api.nvim_exec_autocmds("User", { pattern = "CocDiagnosticChange" })
    return assert(pending[#pending])
  end

  local function count() return diagnostics.get(opts)[buf].count end

  before_each(function()
    original, initialized = vim.fn.CocActionAsync, vim.g.coc_service_initialized
    vim.g.coc_service_initialized = 1
    pending = {}
    -- Store the callbacks so each test controls reply order without a CoC server.
    vim.fn.CocActionAsync = function(_, callback) table.insert(pending, callback) end
    line.setup({ options = opts })
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, vim.fn.tempname())
    errors = { { file = vim.api.nvim_buf_get_name(buf), level = 1 } }
  end)

  after_each(function()
    vim.fn.CocActionAsync, vim.g.coc_service_initialized = original, initialized
    vim.api.nvim_buf_delete(buf, { force = true })
    line.setup({})
  end)

  it("ignores an older error response after a newer clear", function()
    local older, newer = request(), request()
    newer(vim.NIL, {})
    older(vim.NIL, errors)
    assert.equals(0, count())
  end)

  it("publishes only the latest request even when callbacks arrive in order", function()
    local older, newer = request(), request()
    older(vim.NIL, errors)
    assert.equals(0, count())
    newer(vim.NIL, errors)
    assert.equals(1, count())
  end)

  it("removes its listener and old summaries when changing providers", function()
    request()(vim.NIL, errors)
    assert.equals(1, count())
    line.setup({})
    vim.api.nvim_exec_autocmds("User", { pattern = "CocDiagnosticChange" })
    assert.equals(1, #pending)
    line.setup({ options = opts })
    assert.equals(0, count())
  end)

  it("invalidates pending callbacks across provider switches", function()
    local older = request()
    line.setup({ options = { diagnostics = "nvim_lsp" } })
    line.setup({ options = opts })
    older(vim.NIL, errors)
    assert.equals(0, count())
    request()(vim.NIL, errors)
    assert.equals(1, count())
  end)
end)
