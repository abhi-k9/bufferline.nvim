local line = require("bufferline")
local api = vim.api
local function hover(enabled) line.setup({ options = { hover = { enabled = enabled, delay = 1 } } }) end

describe("deferred UI lifecycle", function()
  it("releases its hover mappings and ignores a callback queued before disable", function()
    local move_event, defer, position = vim.o.mousemoveevent, vim.defer_fn, vim.fn.getmousepos
    vim.o.mousemoveevent = true
    local pending, reads = {}, 0
    -- Closing a timer can leave a callback queued. Retain it so the test can
    -- deliver the old callback after the replacement handler is installed.
    vim.defer_fn = function(callback)
      local timer = assert(vim.uv.new_timer())
      pending[#pending + 1] = function()
        if not timer:is_closing() then timer:close() end
        callback()
      end
      return timer
    end
    vim.fn.getmousepos = function()
      reads = reads + 1
      return { screenrow = 2 }
    end
    local replacement = function() end
    local ok, err = pcall(function()
      hover(true)
      vim.fn.maparg("<MouseMove>", "n", false, true).callback()
      vim.keymap.set("i", "<MouseMove>", replacement)
      hover(false)
      assert.equals("", vim.fn.maparg("<MouseMove>", "n"))
      assert.equals(0, #api.nvim_get_autocmds({ group = "BufferLineHover" }))
      hover(true)
      assert.equals(replacement, vim.fn.maparg("<MouseMove>", "i", false, true).callback)
      assert.equals(1, #api.nvim_get_autocmds({ group = "BufferLineHover" }))
      vim.fn.maparg("<MouseMove>", "n", false, true).callback()
      pending[1]()
      assert.equals(0, reads)
      pending[2]()
      assert.equals(1, reads)
    end)
    hover(false)
    pcall(vim.keymap.del, "i", "<MouseMove>")
    vim.defer_fn, vim.fn.getmousepos, vim.o.mousemoveevent = defer, position, move_event
    assert.is_true(ok, tostring(err))
  end)

  it("coalesces diagnostic handler redraws and accepts later requests", function()
    line.setup({ options = { diagnostics = "nvim_lsp" } })
    local drained = false
    vim.schedule(function() drained = true end)
    assert.is_true(vim.wait(500, function() return drained end))
    local schedule, queued = vim.schedule, {}
    vim.schedule = function(callback) queued[#queued + 1] = callback end
    local ok, err = pcall(function()
      local handler = vim.diagnostic.handlers.bufferline
      for _ = 1, 20 do
        handler.hide()
        handler.show()
      end
      assert.equals(1, #queued)
      queued[1]()
      handler.show()
      assert.equals(2, #queued)
      queued[2]()
    end)
    vim.schedule = schedule
    assert.is_true(ok, tostring(err))
  end)
end)
