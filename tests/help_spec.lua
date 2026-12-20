-- Exercise the examples as a reader would copy them, including the nested
-- options table. Checking the input also catches a missing default that
-- setup() would otherwise silently supply.
local help = table.concat(vim.fn.readfile("doc/bufferline.txt"), "\n")
local line = require("bufferline")
local config = require("bufferline.config")
local function example(tag)
  local _, start = assert(help:find("*bufferline-" .. tag .. "*", 1, true))
  local code = assert(help:match(">lua\n(.-)\n<", start))
  assert(loadstring(code, "bufferline-" .. tag))()
  return config.get().user.options
end

describe("user help examples", function()
  it("keeps every Lua block syntactically complete", function()
    for code in help:gmatch(">lua\n(.-)\n<") do
      assert(loadstring(code))
    end
  end)

  it("documents each registered command and resolves the README help topics", function()
    line.setup({})
    local registered = vim.api.nvim_get_commands({})
    for name in pairs(registered) do
      if name:match("^BufferLine") then assert(help:find("*:" .. name .. "*", 1, true), name) end
    end
    for name in help:gmatch("%*:(BufferLine%w+)%*") do
      assert(registered[name], name)
    end
    local readme = table.concat(vim.fn.readfile("README.md"), "\n")
    for topic in readme:gmatch(":help (bufferline[%w%-]+)") do
      assert(help:find("*" .. topic .. "*", 1, true), topic)
    end
  end)

  it("lists the effective buffer-mode defaults", function()
    line.setup({})
    local expected = vim.deepcopy(config.options)
    assert.same(expected, example("defaults"))
  end)

  it("keeps the filtering and grouping examples runnable", function()
    local filter = example("filtering").custom_filter
    local buf = vim.api.nvim_get_current_buf()
    vim.bo[buf].filetype = "help"
    assert.is_true(filter(buf, { buf }))
    assert.is_false(filter(buf, { buf, buf + 1 }))
    local items = example("groups").groups.items
    assert.is_true(items[1].matcher({ name = "test_spec.lua" }))
    assert.is_true(items[3].matcher({ name = "README.md" }))
    assert.is_false(items[3].matcher({ name = "README.md.lua" }))
  end)
end)
