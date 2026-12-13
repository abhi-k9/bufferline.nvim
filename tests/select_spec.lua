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

  it("offers hidden entries on a marker click without rerunning number formatters", function()
    local calls = 0
    vim.o.columns = 48
    line.setup({
      options = {
        clickable_trunc_markers = true,
        numbers = function(item)
          calls = calls + 1
          return tostring(item.jump_position)
        end,
      },
    })
    for _ = 1, 10 do
      api.nvim_create_buf(true, false)
    end
    assert.is_truthy(nvim_bufferline():find("handle_truncation", 1, true))
    local shown
    vim.ui.select = function(items, _, choose)
      shown = #items
      choose(items[#items])
    end
    local before = calls
    ___bufferline_private.handle_truncation(0, 1, "l")
    assert.is_true(vim.wait(500, function() return shown ~= nil end))
    assert.equals(11, shown)
    assert.equals(before, calls)
    assert.equals(state.components[11].id, api.nvim_get_current_buf())
  end)

  it("lets the host choose a file window for selection and numeric jumps", function()
    local api = vim.api
    local editor = api.nvim_get_current_win()
    local target = api.nvim_create_buf(true, false)
    vim.cmd("topleft vnew")
    local sidebar = api.nvim_get_current_buf()
    vim.bo[sidebar].buflisted = false
    line.setup({ options = { open_buffer = function(id) api.nvim_win_set_buf(editor, id) end } })
    vim.ui.select = function(items, _, choose) choose(items[#items]) end
    line.select()
    assert.equals(sidebar, api.nvim_get_current_buf())
    assert.equals(target, api.nvim_win_get_buf(editor))
    nvim_bufferline()
    line.go_to(1, true)
    assert.equals(sidebar, api.nvim_get_current_buf())
    assert.equals(state.components[1].id, api.nvim_win_get_buf(editor))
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

describe("delayed choices and live actions", function()
  local select, getchar = vim.ui.select, vim.fn.getchar
  after_each(function()
    vim.ui.select, vim.fn.getchar = select, getchar
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    line.setup({})
  end)

  it("rejects superseded, cancelled, filtered and cross-tab responses", function()
    local target = api.nvim_get_current_buf()
    local keep = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(keep)
    local accepted = true
    local opts = { options = { custom_filter = function(id) return accepted or id ~= target end } }
    line.setup(opts)
    local choices = {}
    vim.ui.select = function(items, _, callback)
      choices[#choices + 1] = function() callback(items[1]) end
    end
    line.select()
    line.select()
    choices[1]()
    assert.equals(keep, api.nvim_get_current_buf())
    accepted = false
    choices[2]()
    assert.equals(keep, api.nvim_get_current_buf())
    accepted = true
    line.select()
    line.setup(opts)
    choices[3]()
    assert.equals(keep, api.nvim_get_current_buf())
    line.select()
    vim.cmd.tabnew()
    local new = api.nvim_get_current_buf()
    choices[4]()
    assert.equals(new, api.nvim_get_current_buf())
  end)

  it("targets a listed buffer before any redraw without borrowing its window", function()
    local source = api.nvim_get_current_buf()
    local id = api.nvim_create_buf(true, false)
    line.setup({})
    line.toggle_pin(id)
    assert.is_true(line.is_pinned(id))
    assert.equals(source, api.nvim_get_current_buf())
    assert.equals(id, line.get_elements({ refresh = true }).elements[1].id)
    vim.bo[id].buflisted = false
    line.toggle_pin(id)
    assert.is_true(line.is_pinned(id))
    assert.equals(1, #line.get_elements({ refresh = true }).elements)
  end)

  it("keeps a key for a late active entry and restores state on interruption", function()
    for _ = 1, 10 do
      api.nvim_set_current_buf(api.nvim_create_buf(true, false))
    end
    line.setup({ options = { pick = { alphabet = "ab" }, compact = true } })
    state.is_picking = true
    nvim_bufferline()
    assert.equals("b", state.components[#state.components].letter)
    state.is_picking = false
    local called = false
    vim.fn.getchar = function()
      called = true
      error("interrupted")
    end
    line.pick()
    assert.is_true(called)
    assert.is_false(state.is_picking)
  end)

  it("does not close an unseen entry or reuse a key after a setup", function()
    local calls = 0
    local opts = { options = { close_command = function() calls = calls + 1 end } }
    line.setup(opts)
    for _ = 1, 10 do
      api.nvim_create_buf(true, false)
    end
    nvim_bufferline()
    vim.fn.getchar = function() return vim.fn.char2nr(state.components[#state.components].letter) end
    line.close_with_pick()
    vim.fn.getchar = function()
      local key = state.visible_components[1].letter
      line.setup(opts)
      return vim.fn.char2nr(key)
    end
    line.close_with_pick()
    assert.equals(0, calls)
    assert.is_false(state.is_picking)
  end)
end)
