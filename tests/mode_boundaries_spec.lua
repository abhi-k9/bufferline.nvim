local api = vim.api
local line = require("bufferline")
local groups = line.groups
local state = require("bufferline.state")

local function setup(options)
  line.setup({ options = options })
  nvim_bufferline()
end

local function add(name)
  local id = api.nvim_create_buf(true, false)
  api.nvim_buf_set_name(id, name)
  return id
end

local function pin(id) groups.add_element("pinned", { id = id }) end

describe("buffer and tab identities", function()
  after_each(function()
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    vim.g.BufferlinePositions = nil
    state.custom_sort = nil
    line.setup({})
  end)

  it("never uses a tab handle as a pin target", function()
    -- In a fresh editor the first buffer and tab share the numeric handle 1.
    local first = api.nvim_get_current_buf()
    assert.equals(first, api.nvim_get_current_tabpage())
    local current = add("current.lua")
    api.nvim_set_current_buf(current)
    setup({ mode = "tabs" })
    vim.cmd.BufferLineTogglePin()
    assert.is_false(line.is_pinned(first))
    assert.is_false(line.is_pinned(current))
  end)

  it("discards stale close targets across setup, even before the next redraw", function()
    local draft = add("draft.lua")
    api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved" })
    setup({})
    pin(draft)
    nvim_bufferline()
    line.setup({ options = { mode = "tabs" } })
    vim.cmd.BufferLineGroupClose("pinned")
    assert.same({}, line.get_elements().elements)
    nvim_bufferline()
    vim.cmd.BufferLineGroupClose("pinned")
    assert.same({ "unsaved" }, api.nvim_buf_get_lines(draft, 0, -1, false))
    assert.is_true(line.is_pinned(draft))
  end)

  it("resolves group close against the live scope and releases only closed pins", function()
    local target, hidden, refused = add("target"), add("hidden"), add("refused")
    local calls = {}
    setup({
      close_command = function(id)
        calls[#calls + 1] = id
        if id == target then vim.cmd.bdelete(id) end
      end,
    })
    for _, id in ipairs({ target, hidden, refused }) do
      pin(id)
    end
    nvim_bufferline()
    vim.bo[hidden].buflisted = false
    vim.cmd.BufferLineGroupClose("pinned")
    assert.same({ target, refused }, calls)
    assert.is_false(line.is_pinned(target))
    assert.is_true(line.is_pinned(hidden))
    assert.is_true(line.is_pinned(refused))
    assert.is_truthy(vim.g.BufferlinePinnedBuffers:find("hidden", 1, true))
  end)

  it("respects disabled bulk tab closes and stops after a callback replaces setup", function()
    vim.cmd.tabnew()
    setup({ mode = "tabs", close_command = false })
    line.close_others()
    assert.equals(2, #api.nvim_list_tabpages())
    add("another")
    local calls = 0
    setup({
      close_command = function()
        calls = calls + 1
        line.setup({
          options = { mode = "tabs", close_command = function() error("buffer ID passed to tab close") end },
        })
      end,
    })
    line.close_others()
    assert.equals(1, calls)
  end)

  it("skips a buffer that left scope before a bulk close", function()
    local hidden = add("hidden")
    local calls = {}
    setup({ close_command = function(id) calls[#calls + 1] = id end })
    vim.bo[hidden].buflisted = false
    line.close_others()
    assert.same({}, calls)
  end)

  it("honors a disabled close action even in a collapsed group", function()
    setup({ close_command = false })
    local id = add("keep.lua")
    pin(id)
    groups.set_hidden("pinned", true)
    nvim_bufferline()
    vim.cmd.BufferLineGroupClose("pinned")
    assert.is_true(line.is_pinned(id))
  end)

  it("does not append click handlers to reused separator lists", function()
    local shared = { { text = "files" } }
    local files = {
      name = "files",
      matcher = function() return true end,
      separator = { style = function() return { sep_start = shared } end },
    }
    setup({ groups = { items = { files } } })
    local first = nvim_bufferline()
    assert.equals(first, nvim_bufferline())
    assert.equals(1, #shared)
    assert.is_truthy(first:find("handle_group_click", 1, true))
  end)

  it("rebuilds matchers, priorities and manual memberships while retaining pins", function()
    setup({ groups = { items = { { name = "old", matcher = function() return true end } } } })
    local id = add("pinned.lua")
    pin(id)
    groups.add_element("old", { id = api.nvim_get_current_buf() })
    setup({})
    assert.is_nil(groups.get_by_id("old"))
    assert.equals("ungrouped", state.components[2].group)
    assert.is_true(line.is_pinned(id))
    setup({
      groups = {
        items = {
          { name = "a", priority = 20, matcher = function() return true end },
          { name = "b", priority = 20, matcher = function() return true end },
        },
      },
    })
    assert.equals("a", state.components[2].group)
  end)

  it("skips a queued group close when the buffer leaves scope", function()
    setup({})
    local id = add("later.lua")
    pin(id)
    nvim_bufferline()
    vim.cmd.BufferLineGroupClose("pinned")
    vim.bo[id].buflisted = false
    local done = false
    vim.schedule(function() done = true end)
    assert.is_true(vim.wait(500, function() return done end))
    assert.is_true(api.nvim_buf_is_loaded(id))
    assert.is_true(line.is_pinned(id))
  end)

  it("cycles exactly once using native navigation while the line is hidden", function()
    setup({})
    local second = add("next.lua")
    add("last.lua")
    nvim_bufferline()
    vim.o.showtabline = 0
    line.cycle(1)
    assert.equals(second, api.nvim_get_current_buf())
  end)

  it("allows reusing the original options table across modes", function()
    local config = require("bufferline.config")
    local opts = { options = { mode = "buffers", groups = { options = { toggle_hidden_on_enter = false } } } }
    line.setup(opts)
    assert.is_nil(opts.options.close_command)
    opts.options.mode = "tabs"
    line.setup(opts)
    assert.equals(require("bufferline.utils").close_tab, config.options.close_command)
  end)

  it("wraps within an entirely pinned list", function()
    setup({ move_wraps_at_ends = true })
    local current = api.nvim_get_current_buf()
    pin(current)
    pin(add("next.lua"))
    pin(add("last.lua"))
    nvim_bufferline()
    vim.cmd.BufferLineMoveNext()
    nvim_bufferline()
    assert.equals(current, state.components[2].id)
    vim.cmd.BufferLineMovePrev()
    nvim_bufferline()
    vim.cmd.BufferLineMovePrev()
    nvim_bufferline()
    assert.equals(current, state.components[3].id)
  end)

  it("moves and sorts native tabs while preserving buffer order and current tab", function()
    local first = api.nvim_get_current_tabpage()
    api.nvim_buf_set_name(0, "z.lua")
    local other = add("a.lua")
    setup({})
    line.move_to(1, 2)
    local saved = vim.g.BufferlinePositions
    vim.cmd("tab sbuffer " .. other)
    local second = api.nvim_get_current_tabpage()
    setup({ mode = "tabs" })
    vim.cmd.BufferLineMovePrev()
    nvim_bufferline()
    assert.same({ second, first }, api.nvim_list_tabpages())
    assert.equals(second, state.components[1].id)
    line.move_to(1, 2)
    assert.same({ first, second }, api.nvim_list_tabpages())
    vim.cmd.BufferLineSortByDirectory()
    nvim_bufferline()
    assert.same({ second, first }, api.nvim_list_tabpages())
    assert.equals(second, api.nvim_get_current_tabpage())
    assert.equals(saved, vim.g.BufferlinePositions)
    setup({})
    assert.equals(other, state.components[1].id)
  end)

  it("filters once per distinct buffer with the full window list in tabs mode", function()
    local original = api.nvim_get_current_buf()
    vim.cmd.split()
    vim.cmd.new()
    local calls = {}
    setup({
      mode = "tabs",
      custom_filter = function(id, ids)
        assert.equals(3, #ids)
        calls[id] = (calls[id] or 0) + 1
        return id == original
      end,
    })
    assert.equals(original, state.components[1].buf)
    assert.equals(1, calls[original])
    assert.equals(1, calls[api.nvim_get_current_buf()])
    setup({ mode = "tabs", custom_filter = function() return false end })
    assert.equals(1, #state.components)
    assert.equals(3, #state.components[1].buffers)
  end)

  it("renders literal format codes in duplicate directories", function()
    api.nvim_buf_set_name(0, "100%f/init.lua")
    add("other/init.lua")
    setup({ show_buffer_icons = false })
    local text = api.nvim_eval_statusline(nvim_bufferline(), { use_tabline = true, maxwidth = 180 }).str
    assert.is_truthy(text:find("100%f" .. require("bufferline.utils").path_sep .. "init.lua", 1, true))
    assert.is_nil(text:find("100100", 1, true))
  end)
end)
