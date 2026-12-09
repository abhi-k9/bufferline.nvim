local api = vim.api
local line = require("bufferline")
local state = require("bufferline.state")

describe("Compact rendering", function()
  local columns = vim.o.columns

  after_each(function()
    vim.o.columns = columns
    vim.diagnostic.reset()
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
  end)

  it("retains the active label, position and compact diagnostics at narrow widths", function()
    line.setup({
      options = {
        compact = true,
        diagnostics = "nvim_lsp",
        diagnostics_indicator = function() return "Errors and warnings with verbose labels" end,
        numbers = function(opts) return tostring(opts.jump_position) end,
        show_buffer_icons = false,
        tab_size = 60,
      },
    })
    vim.cmd.edit("other.txt")
    vim.cmd.tabnew()
    vim.cmd("edit " .. vim.fn.fnameescape("active%.txt"))
    local active = api.nvim_get_current_buf()
    vim.diagnostic.set(api.nvim_create_namespace("bufferline-test-compact"), active, {
      { lnum = 0, col = 0, message = "test error", severity = vim.diagnostic.severity.ERROR },
      { lnum = 0, col = 0, message = "test warning", severity = vim.diagnostic.severity.WARN },
    })
    local function text(width)
      -- Evaluate the format as Neovim does so assertions see the literal "%"
      -- in the filename and the text that fits at this width.
      vim.o.columns = width
      local format = nvim_bufferline()
      return api.nvim_eval_statusline(format, { use_tabline = true, maxwidth = width }).str
    end
    local wide = text(240)
    assert.is_truthy(wide:find("Errors and warnings", 1, true))
    local position
    for _, item in ipairs(state.components) do
      if item.id == active then position = item.jump_position end
    end
    local narrow = text(48)
    assert.is_truthy(narrow:find(position .. " active%.txt E1+", 1, true))
    assert.is_nil(narrow:find("other.txt", 1, true))
    assert.equals(active, state.visible_components[1].id)
    assert.equals(position, state.visible_components[1].jump_position)
    line.go_to(position, true)
    assert.equals(active, api.nvim_get_current_buf())
  end)

  it("gives the active label priority over oversized custom areas", function()
    line.setup({
      options = {
        compact = true,
        custom_areas = { left = function() return { { text = ("side "):rep(10) } } end },
      },
    })
    vim.cmd.edit("界界界界界界界界.txt")
    vim.o.columns = 12
    local format = nvim_bufferline()
    local screen = api.nvim_eval_statusline(format, { use_tabline = true, maxwidth = 12 })
    assert.is_truthy(screen.str:find("界", 1, true))
    assert.is_nil(screen.str:find("side", 1, true))
    assert.is_true(screen.width <= 12)
  end)
end)
