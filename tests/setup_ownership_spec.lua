local line = require("bufferline")
local handlers = vim.diagnostic.handlers
local function setup(provider, updates)
  line.setup({ options = { diagnostics = provider, diagnostics_update_on_event = updates } })
end

describe("setup ownership", function()
  after_each(function()
    if handlers.bufferline then handlers.bufferline = nil end
    setup(false, false)
  end)

  it("registers each core listener exactly once across three setups", function()
    local function counts()
      local result = {}
      for _, event in ipairs({ "BufRead", "BufEnter", "BufferLineHoverOver", "BufferLineHoverOut" }) do
        local filter = { event = event }
        if event:match("^BufferLine") then filter = { event = "User", pattern = event } end
        result[event] = #vim.api.nvim_get_autocmds(filter)
      end
      return result
    end
    setup(false, false)
    local once = counts()
    setup(false, false)
    setup(false, false)
    assert.same(once, counts())
  end)

  it("reuses its handler and releases it when updates or the provider change", function()
    setup("nvim_lsp", true)
    local owned = handlers.bufferline
    assert.is_function(owned.show)
    setup("nvim_lsp", true)
    assert.equals(owned, handlers.bufferline)
    local ui = require("bufferline.ui")
    local refresh, calls = ui.refresh, 0
    ui.refresh = function() calls = calls + 1 end
    local ok, err = pcall(handlers.bufferline.show)
    ui.refresh = refresh
    assert.is_true(ok, tostring(err))
    assert.equals(1, calls)
    setup("nvim_lsp", false)
    assert.is_nil(handlers.bufferline)
    setup("nvim_lsp", true)
    setup("coc", true)
    assert.is_nil(handlers.bufferline)
  end)

  it("preserves an independent replacement through enable and disable", function()
    setup("nvim_lsp", true)
    local replacement = { show = function() end }
    handlers.bufferline = replacement
    setup("nvim_lsp", true)
    setup(false, true)
    assert.equals(replacement, handlers.bufferline)
  end)
end)
