local api = vim.api
local line = require("bufferline")
local supers = { "¹", "²", "³" }

describe("numeric jump labels", function()
  local ids, labels, columns

  before_each(function()
    columns = vim.o.columns
    vim.o.columns = 180
    ids, labels = {}, {}
    line.setup({
      options = {
        sort_by = "id",
        show_buffer_icons = false,
        numbers = function(opts)
          labels[opts.id] = opts
          return opts.raise(opts.jump_position)
        end,
      },
    })
    for _, name in ipairs({ "alpha", "beta", "gamma" }) do
      vim.cmd.edit(name)
      table.insert(ids, api.nvim_get_current_buf())
    end
    _G.nvim_bufferline()
  end)

  after_each(function()
    vim.o.columns = columns
    vim.cmd("silent %bwipeout!")
    require("bufferline.state").set({ custom_sort = vim.NIL })
  end)

  local function check(order)
    for i, id in ipairs(order) do
      local rendered = _G.nvim_bufferline()
      assert.equals(i, labels[id].jump_position)
      assert.is_truthy(rendered:find(supers[i], 1, true))
      vim.cmd.BufferLineGoToBuffer(tostring(i))
      assert.equals(id, api.nvim_get_current_buf())
    end
    vim.cmd.BufferLineGoToBuffer("-1")
    assert.equals(order[#order], api.nvim_get_current_buf())
  end

  it("keeps ordinal and jump position distinct through pin and unpin", function()
    vim.cmd.BufferLineTogglePin()
    check({ ids[3], ids[1], ids[2] })
    assert.equals(3, labels[ids[3]].ordinal)
    api.nvim_set_current_buf(ids[3])
    _G.nvim_bufferline()
    vim.cmd.BufferLineTogglePin()
    check(ids)
  end)

  it("follows manual moves", function()
    vim.cmd.BufferLineMovePrev()
    check({ ids[1], ids[3], ids[2] })
  end)

  it("renumbers the current tab's listed buffers", function()
    vim.cmd.tabnew()
    local scratch = api.nvim_get_current_buf()
    api.nvim_set_current_buf(ids[2])
    api.nvim_buf_delete(scratch, {})
    vim.bo[ids[1]].buflisted = false -- scope.nvim's TabEnter visibility boundary
    check({ ids[2], ids[3] })
    vim.cmd.tabclose()
    vim.bo[ids[1]].buflisted = true
    check(ids)
  end)

  it("keeps first and last jumps stable when labels are clipped", function()
    vim.cmd.BufferLineTogglePin()
    check({ ids[3], ids[1], ids[2] })
    vim.o.columns = 35
    _G.nvim_bufferline()
    assert.is_true(#require("bufferline.state").visible_components < 3)
    vim.cmd.BufferLineGoToBuffer("1")
    assert.equals(ids[3], api.nvim_get_current_buf())
    _G.nvim_bufferline()
    vim.cmd.BufferLineGoToBuffer("-1")
    assert.equals(ids[2], api.nvim_get_current_buf())
  end)
end)
