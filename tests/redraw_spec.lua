local api = vim.api
local line = require("bufferline")

describe("listed buffers during redraw", function()
  local getbufinfo, gettabinfo = vim.fn.getbufinfo, vim.fn.gettabinfo
  local showtabline

  before_each(function() showtabline = vim.o.showtabline end)
  after_each(function()
    vim.fn.getbufinfo, vim.fn.gettabinfo = getbufinfo, gettabinfo
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    vim.o.showtabline = showtabline
  end)

  it("takes one snapshot and toggles from the unfiltered count", function()
    local first = api.nvim_get_current_buf()
    local hidden = api.nvim_create_buf(false, false)
    local candidates
    line.setup({
      options = {
        always_show_bufferline = false,
        custom_filter = function(id, ids)
          candidates = ids
          return id == first
        end,
      },
    })
    local calls = 0
    vim.fn.getbufinfo = function(...)
      calls = calls + 1
      return getbufinfo(...)
    end
    local function check(expected, visibility)
      calls = 0
      nvim_bufferline()
      assert.equals(1, calls)
      assert.same(expected, candidates)
      assert.equals(visibility, vim.o.showtabline)
      assert.equals(1, #line.get_elements().elements)
    end
    check({ first }, 0)
    vim.bo[hidden].buflisted = true
    check({ first, hidden }, 2)
    vim.bo[hidden].buflisted = false
    check({ first }, 0)
  end)

  it("skips unused tab metadata but keeps the tab close button", function()
    line.setup({})
    vim.fn.gettabinfo = function() error("queried metadata for invisible tab indicators") end
    assert.is_nil(nvim_bufferline():find("%999X", 1, true))
    line.setup({ options = { show_tab_indicators = false } })
    vim.cmd.tabnew()
    assert.is_truthy(nvim_bufferline():find("%999X", 1, true))
  end)

  it("toggles tabs independently of the listed buffer count", function()
    line.setup({ options = { mode = "tabs", always_show_bufferline = false } })
    api.nvim_create_buf(true, false)
    vim.fn.getbufinfo = function() error("tab mode collected buffer information") end
    nvim_bufferline()
    assert.equals(0, vim.o.showtabline)
    vim.cmd.tabnew()
    nvim_bufferline()
    assert.equals(2, vim.o.showtabline)
    vim.cmd.tabclose()
    nvim_bufferline()
    assert.equals(0, vim.o.showtabline)
  end)
end)
