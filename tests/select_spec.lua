local api = vim.api
local line = require("bufferline")
local state = require("bufferline.state")

describe("BufferLineSelect", function()
  local original_select = vim.ui.select
  local columns = vim.o.columns

  after_each(function()
    vim.ui.select = original_select
    vim.o.columns = columns
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
  end)

  it("shows clipped and collapsed buffers with context and excludes unlisted buffers", function()
    vim.o.columns = 18
    line.setup({
      options = {
        groups = { items = { { name = "work", matcher = function(item) return item.path:find("/two/") end } } },
        tab_size = 36,
      },
    })
    vim.cmd.edit("one/common.txt")
    local pinned = api.nvim_get_current_buf()
    line.groups.add_element("pinned", { id = pinned })
    vim.cmd.edit("two/common.txt")
    local edited = api.nvim_get_current_buf()
    api.nvim_buf_set_lines(edited, 0, -1, false, { "modified" })
    vim.cmd.edit("current.txt")
    line.groups.set_hidden("work", true)
    vim.fn.bufadd("other-scope.txt")

    vim.ui.select = function(items, opts, on_choice)
      assert.equals("bufferline_buffer", opts.kind)
      assert.equals(3, #items)
      assert.equals(0, #state.visible_components)
      assert.equals(pinned, items[1].id)
      assert.is_truthy(opts.format_item(items[1]):find("one [pinned]", 1, true))
      for _, item in ipairs(items) do
        if item.id == edited then
          assert.is_truthy(opts.format_item(item):find("two [modified]", 1, true))
          return on_choice(item)
        end
      end
      error("The collapsed item is missing")
    end
    vim.cmd.BufferLineSelect()
    assert.equals(edited, api.nvim_get_current_buf())
  end)

  it("handles cancellation and an asynchronous choice that leaves the buffer scope", function()
    line.setup({})
    vim.cmd.edit("earlier.txt")
    local earlier = api.nvim_get_current_buf()
    vim.cmd.edit("current.txt")
    local current = api.nvim_get_current_buf()
    vim.ui.select = function(items, _, choose)
      choose(nil)
      assert.equals(current, api.nvim_get_current_buf())
      vim.bo[earlier].buflisted = false
      choose(items[1])
    end
    line.select()
    assert.equals(current, api.nvim_get_current_buf())
  end)

  it("switches tabpages in tabs mode", function()
    line.setup({ options = { mode = "tabs" } })
    vim.cmd.edit("first.txt")
    local first = api.nvim_get_current_tabpage()
    vim.cmd("tab sbuffer " .. api.nvim_get_current_buf())
    vim.ui.select = function(items, opts, choose)
      assert.equals("bufferline_tabpage", opts.kind)
      assert.equals(2, #items)
      assert.is_truthy(opts.format_item(items[1]):find("[tab 1]", 1, true))
      choose(items[1])
    end
    vim.cmd.BufferLineSelect()
    assert.equals(first, api.nvim_get_current_tabpage())
  end)
end)
