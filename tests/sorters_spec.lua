---@diagnostic disable: need-check-nil
describe("Sorters - ", function()
  local utils = require("bufferline.utils")
  local bufferline ---@module "bufferline"
  local sorters ---@module "bufferline.sorters"
  local state ---@type bufferline.State

  before_each(function()
    package.loaded["bufferline"] = nil
    package.loaded["bufferline.state"] = nil
    package.loaded["bufferline.commands"] = nil
    package.loaded["bufferline.sorters"] = nil

    bufferline = require("bufferline")
    state = require("bufferline.state")
    sorters = require("bufferline.sorters")
  end)

  after_each(function() vim.cmd("silent %bwipeout!") end)

  it("should always return a list", function()
    bufferline.setup({ options = { sort_by = "none" } })
    local bufs = { { id = 12 }, { id = 2 }, { id = 3 }, { id = 8 } }
    local list = sorters.sort(bufs)
    assert.is_true(utils.is_list(list))
  end)

  it("should return an unsorted list sort is none", function()
    bufferline.setup({ options = { sort_by = "none" } })
    local bufs = { { id = 12 }, { id = 2 }, { id = 3 }, { id = 8 } }
    local list = sorters.sort(bufs)
    assert.is_true(utils.is_list(list))
    local ids = vim.tbl_map(function(buf) return buf.id end, list)
    assert.same(ids, { 12, 2, 3, 8 })
  end)

  it("computes directory keys at most once per entry and refreshes them on the next sort", function()
    bufferline.setup({})
    local list = {}
    for i = 1, 100 do
      list[i] = { path = tostring(i) .. ".lua" }
    end
    local original, calls = vim.fn.fnamemodify, 0
    vim.fn.fnamemodify = function(...)
      calls = calls + 1
      return original(...)
    end
    local ok, err = pcall(sorters.sort, list, { sort_by = "directory" })
    vim.fn.fnamemodify = original
    assert.is_true(ok, tostring(err))
    assert.is_true(calls <= #list)
    list[1].path = "zzz.lua"
    sorters.sort(list, { sort_by = "directory" })
    assert.equals("zzz.lua", list[#list].path)
  end)

  it("should sort by ID correctly", function()
    bufferline.setup({ options = { sort_by = "id" } })
    local bufs = { { id = 12 }, { id = 2 }, { id = 3 }, { id = 8 } }
    sorters.sort(bufs)
    local ids = vim.tbl_map(function(buf) return buf.id end, bufs)
    assert.same(ids, { 2, 3, 8, 12 })
  end)

  it("should sort by components correctly", function()
    bufferline.setup({ options = { sort_by = "tabs" } })
    vim.cmd("e file1.txt")
    vim.cmd("tabnew file2.txt")
    vim.cmd("tabnew file3.txt")
    vim.cmd("bunload file2.txt")
    local bufs = vim.tbl_map(function(id) return { id = id } end, vim.api.nvim_list_bufs())

    sorters.sort(bufs)

    local buf_names = vim.tbl_map(
      function(buf) return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf.id), ":p:t") end,
      bufs
    )
    assert.same({ "file1.txt", "file3.txt", "file2.txt" }, buf_names)
  end)

  it("ranks a shared buffer by its last displaying tab and refreshes ranks after tabmove", function()
    bufferline.setup({ options = { sort_by = "tabs" } })
    vim.cmd("edit shared.txt")
    local shared = vim.api.nvim_get_current_buf()
    vim.cmd("tabnew middle.txt")
    local middle = vim.api.nvim_get_current_buf()
    vim.cmd("tab sbuffer " .. shared)
    local hidden = vim.fn.bufadd("hidden.txt")
    local elements = { { id = hidden }, { id = shared }, { id = middle } }
    local function order() return utils.get_ids(sorters.sort(elements)) end
    assert.same({ middle, shared, hidden }, order())
    vim.cmd("tabmove 0")
    assert.same({ shared, middle, hidden }, order())
  end)

  it("should add to the end of the buffer list", function()
    bufferline.setup({
      options = {
        sort_by = "insert_at_end",
      },
    })
    vim.cmd("edit! a.txt")
    vim.cmd("edit b.txt")
    vim.cmd("edit c.txt")
    vim.cmd("edit d.txt")
    vim.cmd("edit e.txt")
    nvim_bufferline()
    vim.cmd("b b.txt")
    nvim_bufferline()
    assert.is_equal(2, state.current_element_index)
    vim.cmd("edit g.txt")
    nvim_bufferline()
    local comp = state.components[#state.components]:as_element()
    assert.is_truthy(comp)
    assert.is_true(comp.name:match("g.txt") ~= nil)
  end)

  it("should open the new buffer beside the current", function()
    bufferline.setup({
      options = {
        sort_by = "insert_after_current",
      },
    })
    vim.cmd("edit! a.txt")
    vim.cmd("edit b.txt")
    vim.cmd("edit c.txt")
    vim.cmd("edit d.txt")
    vim.cmd("edit e.txt")
    nvim_bufferline()
    vim.cmd("b b.txt")
    nvim_bufferline()
    assert.is_equal(2, state.current_element_index)
    vim.cmd("edit g.txt")
    nvim_bufferline()
    local comp = state.components[3]
    assert.is_truthy(comp)
    assert.is_true(comp.name:match("g.txt") ~= nil)
  end)

  it("inserts after the rendered current position when a later buffer is pinned", function()
    bufferline.setup({ options = { sort_by = "insert_after_current" } })
    for _, name in ipairs({ "a", "b", "c", "d" }) do
      vim.cmd.edit(name)
    end
    local pinned = vim.api.nvim_get_current_buf()
    bufferline.groups.add_element("pinned", { id = pinned })
    vim.cmd.buffer(vim.fn.bufnr("b"))
    nvim_bufferline()
    assert.equals(3, state.current_element_index)
    vim.cmd.edit("new")
    nvim_bufferline()
    local names = vim.tbl_map(function(item) return item.name end, bufferline.get_elements().elements)
    assert.same({ "d", "a", "b", "new", "c" }, names)
  end)

  it("keeps a newly revealed lower-numbered buffer at the end on repeated redraws", function()
    vim.cmd.edit("a")
    local first = vim.api.nvim_get_current_buf()
    local show_first = false
    bufferline.setup({
      options = {
        sort_by = "insert_at_end",
        custom_filter = function(id) return show_first or id ~= first end,
      },
    })
    vim.cmd.edit("b")
    vim.cmd.edit("c")
    local function order()
      nvim_bufferline()
      return vim.tbl_map(function(item) return item.name end, bufferline.get_elements().elements)
    end
    assert.same({ "b", "c" }, order())
    show_first = true
    assert.same({ "b", "c", "a" }, order())
    assert.same({ "b", "c", "a" }, order())
  end)
end)
