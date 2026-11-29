local api = vim.api
local line = require("bufferline")
local state = require("bufferline.state")

describe("Tabpages", function()
  after_each(function()
    vim.diagnostic.reset()
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    vim.t.name = nil
  end)

  it("renames the requested tab and displays percent signs literally in both modes", function()
    line.setup({ options = { mode = "buffers" } })
    vim.cmd.edit("first.txt")
    local first = api.nvim_get_current_tabpage()
    vim.cmd.tabnew("second.txt")
    vim.cmd("BufferLineTabRename 1 100%done")
    assert.equals("100%done", vim.t[first].name)
    assert.is_nil(vim.t.name)

    local function text()
      local format = nvim_bufferline()
      return api.nvim_eval_statusline(format, { use_tabline = true, maxwidth = 180 }).str
    end
    assert.is_truthy(text():find("100%done", 1, true))

    line.setup({ options = { mode = "tabs" } })
    assert.is_truthy(text():find("100%done", 1, true))
    assert.equals("100%done", line.get_elements().elements[1].name)
  end)

  it("fetches diagnostics once and counts each buffer once per tab", function()
    line.setup({ options = { mode = "tabs", diagnostics = "nvim_lsp" } })
    vim.cmd.edit("shared.txt")
    local first_tab = api.nvim_get_current_tabpage()
    local shared = api.nvim_get_current_buf()
    vim.cmd.split()
    vim.cmd.new()
    local unnamed_one = api.nvim_get_current_buf()
    vim.cmd.new()
    local unnamed_two = api.nvim_get_current_buf()
    vim.cmd("tab sbuffer " .. shared)
    local ns = api.nvim_create_namespace("bufferline-test-tab-diagnostics")
    for _, id in ipairs({ shared, unnamed_one, unnamed_two }) do
      vim.diagnostic.set(ns, id, { { lnum = 0, col = 0, message = "test" } })
    end

    local original_get = vim.diagnostic.get
    local calls = 0
    vim.diagnostic.get = function(...)
      calls = calls + 1
      return original_get(...)
    end
    local ok, err = pcall(nvim_bufferline)
    vim.diagnostic.get = original_get
    assert(ok, err)
    assert.equals(1, calls)
    assert.equals(first_tab, state.components[1].id)
    assert.equals(3, state.components[1].diagnostics.count)
    assert.equals(1, state.components[2].diagnostics.count)
  end)
end)
