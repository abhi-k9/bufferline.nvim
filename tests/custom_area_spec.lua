describe("Custom areas -", function()
  local areas = require("bufferline.custom_area")

  local bufferline

  before_each(function()
    package.loaded["bufferline"] = nil
    bufferline = require("bufferline")
  end)

  it("measures the two sides independently without mutating callback data", function()
    local label = { text = "表%%" }
    bufferline.setup({
      options = {
        custom_areas = {
          left = function() return { label } end,
          right = function() return { { text = "ok" } } end,
        },
      },
    })
    local total, _, _, left, right = areas.get()
    assert.same({ 5, 3, 2 }, { total, left, right })
    assert.same({ text = "表%%" }, label)
  end)

  it("should generate a custom area from config", function()
    bufferline.setup({
      options = {
        custom_areas = {
          left = function() return { { text = "test", fg = "red", bg = "black" } } end,
        },
      },
    })
    local size, left = areas.get()
    assert.is_truthy(left)
    assert.is_equal(4, size)
    assert.is_equal("%#BufferLineLeftCustomAreaText1#test", left)
  end)

  it("should handle sides correctly", function()
    bufferline.setup({
      highlights = {
        fill = {
          fg = "#000000",
        },
      },
      options = {
        custom_areas = {
          left = function() return { { text = "test", fg = "red", bg = "black" } } end,
          right = function() return { { text = "test1", italic = true } } end,
        },
      },
    })
    local size, left, right = areas.get()
    assert.is_equal(9, size)

    assert.is_truthy(left)
    assert.is_equal("%#BufferLineLeftCustomAreaText1#test", left)

    assert.is_truthy(right)
    assert.is_equal("%#BufferLineRightCustomAreaText1#test1", right)
  end)

  it("updates changed styles but does not recreate them for changing text", function()
    local api = vim.api
    local name = "BufferLineLeftCustomAreaText1"
    api.nvim_set_hl(0, name, {})
    local label = { text = "one", fg = "#ff0000" }
    local opts = { options = { custom_areas = { left = function() return { label } end } } }
    bufferline.setup(opts)
    local set, writes = api.nvim_set_hl, 0
    api.nvim_set_hl = function(ns, group, attrs)
      if group == name then writes = writes + 1 end
      return set(ns, group, attrs)
    end
    local ok, err = pcall(function()
      areas.get()
      label.text = "two"
      areas.get()
      assert.equals(1, writes)
      label.fg = "#00ff00"
      areas.get()
      assert.equals(0x00ff00, api.nvim_get_hl(0, { name = name }).fg)
      bufferline.setup(opts)
      label.fg = "#0000ff"
      areas.get()
      assert.equals(0x0000ff, api.nvim_get_hl(0, { name = name }).fg)
      set(0, name, { fg = "#123456" })
      vim.api.nvim_exec_autocmds("ColorScheme", {})
      areas.get()
      assert.equals(0x123456, api.nvim_get_hl(0, { name = name }).fg)
    end)
    api.nvim_set_hl = set
    set(0, name, {})
    assert.is_true(ok, tostring(err))
  end)

  it("should handle user errors gracefully", function()
    bufferline.setup({
      options = {
        custom_areas = {
          left = function() return { { text = { "test" }, fg = "red", bg = "black" } } end,
          right = function() error("This failed mysteriously") end,
        },
      },
    })
    local size, left, right = areas.get()
    assert.is_equal(0, size)
    assert.is_equal("", left)
    assert.is_equal("", right)
  end)
end)
