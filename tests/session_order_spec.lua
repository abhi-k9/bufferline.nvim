local api = vim.api
local utils = require("bufferline.utils")
local state = require("bufferline.state")
local line = require("bufferline")
local key = require("bufferline.constants").positions_key

describe("saved manual order", function()
  local ids, names
  before_each(function()
    line.setup({ options = { sort_by = "id", persist_buffer_sort = true } })
    ids, names = {}, {}
    for _, name in ipairs({ "alpha", "b,[x]", "gamma" }) do
      vim.cmd.edit(vim.fn.fnameescape(name))
      table.insert(ids, api.nvim_get_current_buf())
      table.insert(names, api.nvim_buf_get_name(0))
    end
  end)
  after_each(function()
    vim.g[key] = nil
    state.custom_sort = nil
    vim.cmd("silent %bwipeout!")
  end)

  it("clears a directly assigned order through the state setter", function()
    state.custom_sort = ids
    state.set({ custom_sort = vim.NIL })
    assert.is_nil(state.custom_sort)
  end)

  it("rejects malformed lists and ignores missing, duplicate and unnamed entries", function()
    for _, value in ipairs({ { names[1], {} }, { names[1], false }, { names[1], "bad\0path" } }) do
      vim.g[key] = vim.json.encode(value)
      assert.is_nil(utils.restore_positions())
    end
    vim.g[key] = vim.json.encode({ names[2], names[2], "", names[1] .. "*", names[1] })
    assert.same({ ids[2], ids[1] }, utils.restore_positions())
  end)

  it("restores A after B without inheriting missing, empty or invalid order", function()
    require("bufferline.groups").add_element("pinned", { id = ids[3] })
    local pins = vim.g.BufferlinePinnedBuffers
    local function restore(saved, second)
      api.nvim_exec_autocmds("SessionLoadPre", {})
      vim.g.BufferlinePinnedBuffers = pins
      if saved then vim.g[key] = saved end
      api.nvim_exec_autocmds("SessionLoadPost", {})
      _G.nvim_bufferline()
      vim.cmd.BufferLineGoToBuffer("2")
      assert.equals(second, api.nvim_get_current_buf())
      assert.is_true(line.is_pinned(ids[3]))
    end
    local a = vim.json.encode({ names[2], names[1], names[3] })
    for _, b in ipairs({ false, "[]", "[null]", vim.json.encode({ "/missing" }) }) do
      restore(a, ids[2])
      restore(b, ids[1])
      restore(a, ids[2])
    end
  end)

  it("reapplies the saved order after scoped buffers are created", function()
    local first = names[3]
    api.nvim_buf_delete(ids[3], { force = true })
    api.nvim_exec_autocmds("SessionLoadPre", {})
    vim.g[key] = vim.json.encode({ first, names[2], names[1] })
    api.nvim_exec_autocmds("SessionLoadPost", {})
    assert.same({ ids[2], ids[1] }, state.custom_sort)

    local restored = vim.fn.bufadd(first)
    line.restore_order()
    assert.same({ restored, ids[2], ids[1] }, state.custom_sort)
    assert.is_false(vim.bo[restored].buflisted)
    vim.bo[restored].buflisted = true
    nvim_bufferline()
    line.go_to(1, true)
    assert.equals(restored, api.nvim_get_current_buf())
  end)
end)
