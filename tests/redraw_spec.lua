local api = vim.api
local line = require("bufferline")

describe("listed buffers during redraw", function()
  local list_bufs, gettabinfo = api.nvim_list_bufs, vim.fn.gettabinfo
  local showtabline

  before_each(function() showtabline = vim.o.showtabline end)
  after_each(function()
    api.nvim_list_bufs, vim.fn.gettabinfo = list_bufs, gettabinfo
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    vim.o.showtabline = showtabline
  end)

  it("renders and sorts by tab without copying unrelated tab variables", function()
    line.setup({ options = { sort_by = "tabs", show_tab_indicators = true } })
    vim.cmd.tabnew()
    vim.t.name = { "unrelated" }
    vim.fn.gettabinfo = function() error("copied tab variables") end
    local function check(expected)
      local raw = nvim_bufferline()
      assert.is_truthy(raw:find(expected, 1, true))
    end
    check("%2T 2 ")
    vim.t.name = "100%"
    vim.cmd.tabmove(0)
    check("%1T 100%% ")
    vim.t.name = nil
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
    api.nvim_list_bufs = function(...)
      calls = calls + 1
      return list_bufs(...)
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

  it("keeps visibility local to the active tab and updates it after closing a split", function()
    line.setup({ options = { show_buffer_icons = false } })
    api.nvim_buf_set_name(0, "visible.lua")
    vim.cmd.new()
    assert.is_truthy(nvim_bufferline():find("BufferLineBufferVisible#visible.lua", 1, true))
    vim.cmd.only()
    assert.is_truthy(nvim_bufferline():find("BufferLineBackground#visible.lua", 1, true))
  end)

  it("preserves Neovim filename and extension semantics for icon and name callbacks", function()
    local seen = {}
    line.setup({
      options = {
        get_element_icon = function(opts)
          seen[opts.path] = opts.extension
          return ""
        end,
        name_formatter = function(item)
          assert.equals(vim.fn.fnamemodify(item.path, ":t"), item.name)
          return item.name
        end,
      },
    })
    for i, name in ipairs({ ".env", ".a.b", "a..b", "file.", "file", "界.λ", "file.tar.gz", "100%.lua" }) do
      local id = i == 1 and api.nvim_get_current_buf() or api.nvim_create_buf(true, false)
      api.nvim_buf_set_name(id, "nested.dir/" .. name)
    end
    nvim_bufferline()
    for _, item in ipairs(require("bufferline.state").components) do
      assert.equals(vim.fn.fnamemodify(item.path, ":e"), seen[item.path])
    end
  end)

  it("skips candidates wiped by an earlier formatter", function()
    local first = api.nvim_get_current_buf()
    local other = api.nvim_create_buf(true, false)
    line.setup({
      options = {
        name_formatter = function(item)
          if item.bufnr == first then api.nvim_buf_delete(other, {}) end
        end,
      },
    })
    nvim_bufferline()
    assert.equals(1, #line.get_elements().elements)
  end)

  it("assembles only visible entries without repeating width-dependent callbacks", function()
    for _ = 1, 100 do
      api.nvim_create_buf(true, false)
    end
    local ui, state = require("bufferline.ui"), require("bufferline.state")
    local formatted, clicks, wrap = 0, 0, ui.make_clickable
    line.setup({
      options = {
        show_buffer_icons = false,
        separator_style = "slant",
        numbers = function(n)
          formatted = formatted + 1
          return tostring(n.jump_position)
        end,
        modified_icon = "表",
        buffer_close_icon = "界",
      },
    })
    ui.make_clickable = function(...)
      clicks = clicks + 1
      return wrap(...)
    end
    local ok, raw, segments = pcall(nvim_bufferline)
    ui.make_clickable = wrap
    assert.is_true(ok, tostring(raw))
    assert.equals(#state.components, formatted)
    assert.equals(#state.visible_components * 2, clicks)
    for i, item in ipairs(state.visible_components) do
      assert.equals(ui.get_component_size(segments[i]), item.length)
    end
  end)

  it("does not rescan a visible line on each buffer addition", function()
    api.nvim_create_buf(true, false)
    line.setup({ options = { always_show_bufferline = false } })
    local calls = 0
    api.nvim_list_bufs = function()
      calls = calls + 1
      return list_bufs()
    end
    for _ = 1, 50 do
      api.nvim_create_buf(true, false)
    end
    assert.equals(0, calls)
  end)

  it("jumps and cycles in the new scope before the first redraw", function()
    line.setup({})
    local old = api.nvim_get_current_buf()
    nvim_bufferline()
    vim.cmd.tabnew()
    vim.bo[old].buflisted = false
    local first = api.nvim_get_current_buf()
    local second = api.nvim_create_buf(true, false)
    line.go_to(2, true)
    assert.equals(second, api.nvim_get_current_buf())
    line.cycle(1)
    assert.equals(first, api.nvim_get_current_buf())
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
    api.nvim_list_bufs = function() error("tab mode collected buffer information") end
    nvim_bufferline()
    assert.equals(0, vim.o.showtabline)
    vim.cmd.tabnew()
    nvim_bufferline()
    assert.equals(2, vim.o.showtabline)
    vim.cmd.tabclose()
    nvim_bufferline()
    assert.equals(0, vim.o.showtabline)
  end)

  it("refreshes the hovered entry and releases it after deletion", function()
    local state = require("bufferline.state")
    local current = api.nvim_get_current_buf()
    api.nvim_create_buf(true, false)
    line.setup({ options = { hover = { enabled = true, reveal = { "close" } } } })
    nvim_bufferline()
    require("bufferline.ui").on_hover_over(0, { cursor_pos = 1 })
    assert.equals(current, state.hovered.id)
    api.nvim_buf_set_name(current, vim.fn.tempname())
    nvim_bufferline()
    assert.equals(state.visible_components[1], state.hovered)
    api.nvim_buf_delete(current, { force = true })
    nvim_bufferline()
    assert.is_nil(state.hovered)
  end)
end)
