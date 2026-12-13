local Tabpage = require("bufferline.models").Tabpage

describe("Duplicate Tests - ", function()
  local duplicates
  local config

  before_each(function()
    package.loaded["bufferline.duplicates"] = nil
    duplicates = require("bufferline.duplicates")
    config = require("bufferline.config")
  end)

  it("should mark duplicate files", function()
    config.setup({})
    config.apply()
    local result = duplicates.mark({
      {
        path = "/test/dir_a/dir_b/file.txt",
        name = "file.txt",
        ordinal = 1,
      },
      {
        path = "/test/dir_a/dir_c/file.txt",
        name = "file.txt",
        ordinal = 2,
      },
      {
        path = "/test/dir_a/result.txt",
        name = "result.txt",
        ordinal = 3,
      },
    })
    assert.is_equal(result[1].duplicated, "path")
    assert.is_equal(result[2].duplicated, "path")
    assert.falsy(result[3].duplicated)
    assert.is_equal(#result, 3)
  end)

  it("should show duplicates across groups", function()
    config.setup({ options = { duplicates_across_groups = true } })
    config.apply()
    local result = duplicates.mark({
      {
        path = "/test/dir_a/dir_b/file.txt",
        name = "file.txt",
        ordinal = 1,
        group = "A",
      },
      {
        path = "/test/dir_a/dir_c/file.txt",
        name = "file.txt",
        ordinal = 2,
        group = "A",
      },
      {
        path = "/test/dir_a/dir_d/file.txt",
        name = "file.txt",
        ordinal = 1,
        group = "B",
      },
    })
    assert.is_equal(result[1].duplicated, "path")
    assert.is_equal(result[2].duplicated, "path")
    assert.is_equal(result[3].duplicated, "path")
  end)

  it("should not show duplicates across groups", function()
    config.setup({ options = { duplicates_across_groups = false } })
    config.apply()
    local result = duplicates.mark({
      {
        path = "/test/dir_a/dir_b/file.txt",
        name = "file.txt",
        ordinal = 1,
        group = "A",
      },
      {
        path = "/test/dir_a/dir_c/file.txt",
        name = "file.txt",
        ordinal = 2,
        group = "A",
      },
      {
        path = "/test/dir_a/dir_d/file.txt",
        name = "file.txt",
        ordinal = 1,
        group = "B",
      },
    })
    assert.is_equal(result[1].duplicated, "path")
    assert.is_equal(result[2].duplicated, "path")
    assert.falsy(result[3].duplicated)
  end)

  it("matches every same-group basename regardless of input order", function()
    for _, across in ipairs({ false, true }) do
      config.setup({ options = { duplicates_across_groups = across } })
      config.apply()
      for _, order in ipairs({ { 1, 2, 3 }, { 3, 2, 1 }, { 2, 1, 3 } }) do
        duplicates.reset()
        local files = {}
        for i, id in ipairs(order) do
          files[i] = { path = "/" .. id .. "/index", name = "index", group = id == 1 and "A" or "B", ordinal = i }
        end
        duplicates.mark(files)
        for _, file in ipairs(files) do
          if across or file.group == "B" then
            assert.equals("path", file.duplicated)
            assert.equals(2, file.prefix_count)
          else
            assert.is_nil(file.duplicated)
          end
        end
      end
    end
  end)

  it("recognizes both Windows separators and preserves literal POSIX backslashes", function()
    config.setup({})
    config.apply()
    local utils = require("bufferline.utils")
    local original = utils.path_sep
    local ok, err = pcall(function()
      utils.path_sep = "\\"
      local files = {
        { path = [[D:\work\a/src/init.lua]], name = "init.lua" },
        { path = [[D:/work/b\src\init.lua]], name = "init.lua" },
        { path = [[D:/work/c/src/init.lua]], name = "init.lua" },
      }
      duplicates.mark(files)
      for i, dir in ipairs({ "a", "b", "c" }) do
        assert.equals(3, files[i].prefix_count)
        assert.equals(dir .. [[\src\]], duplicates.ancestor(files[i].path, 3))
      end
      duplicates.reset()
      utils.path_sep = "/"
      assert.equals([[a\src/]], duplicates.ancestor([[/work/a\src/init.lua]], 2))
    end)
    utils.path_sep = original
    duplicates.reset()
    assert(ok, err)
  end)

  it("retains the deepest distinguishing prefix after a shallower match", function()
    config.setup({})
    config.apply()
    local files = {}
    for i, path in ipairs({ "/one/src/index", "/two/src/index", "/three/lib/index" }) do
      files[i] = { path = path, name = "index", ordinal = i }
    end
    duplicates.mark(files)
    assert.same({ 3, 3, 2 }, { files[1].prefix_count, files[2].prefix_count, files[3].prefix_count })
  end)

  it("caps long common suffixes and keeps exact matches distinct from nearby paths", function()
    config.setup({})
    config.apply()
    local sep = require("bufferline.utils").path_sep
    local suffix = ("dir" .. sep):rep(12) .. "init.lua"
    local files = {}
    for i, dir in ipairs({ "a", "b", "a" }) do
      files[i] = { path = dir .. sep .. suffix, name = "init.lua" }
    end
    duplicates.mark(files)
    assert.same({ "element", "path", "element" }, { files[1].duplicated, files[2].duplicated, files[3].duplicated })
    for _, file in ipairs(files) do
      assert.equals(10, file.prefix_count)
    end
  end)

  it("splits only colliding paths and reuses the parts when drawing their prefixes", function()
    config.setup({})
    config.apply()
    local sep = require("bufferline.utils").path_sep
    local paths, directories = {}, { "one", "two", "three" }
    for _, dir in ipairs(directories) do
      paths[#paths + 1] = table.concat({ "", dir, "src", "init.lua" }, sep)
    end
    local unique = "unique.lua"
    local split, calls = vim.split, {}
    vim.split = function(path, ...)
      calls[path] = (calls[path] or 0) + 1
      return split(path, ...)
    end
    local ok, err = pcall(function()
      for render = 1, 2 do
        duplicates.reset()
        local files = { { path = unique, name = unique } }
        for _, path in ipairs(paths) do
          files[#files + 1] = { path = path, name = "init.lua" }
        end
        duplicates.mark(files)
        for i, path in ipairs(paths) do
          assert.equals(3, files[i + 1].prefix_count)
          assert.equals(directories[i] .. sep .. "src" .. sep, duplicates.ancestor(path, 3))
          assert.equals(render, calls[path])
        end
        assert.is_nil(calls[unique])
      end
    end)
    vim.split = split
    assert(ok, err)
  end)

  it("should return the correct prefix count", function()
    local result = duplicates.mark({
      {
        path = "/test/dir_a/dir_b/file.txt",
        name = "file.txt",
        ordinal = 1,
      },
      {
        path = "/test/dir_a/dir_c/file.txt",
        name = "file.txt",
        ordinal = 2,
      },
      {
        path = "/test/dir_a/result.txt",
        name = "result.txt",
        ordinal = 3,
      },
    })
    assert.equal(result[1].prefix_count, 2)
    assert.equal(result[2].prefix_count, 2)
    assert.falsy(result[3].prefix_count)
  end)

  it("should indicate if a buffer is exactly the same as another", function()
    local result = duplicates.mark({
      {
        path = "/test/dir_a/dir_b/file.txt",
        name = "file.txt",
        ordinal = 1,
      },
      {
        path = "/test/dir_a/dir_b/file.txt",
        name = "file.txt",
        ordinal = 2,
      },
      {
        path = "/test/dir_a/result.txt",
        name = "result.txt",
        ordinal = 3,
      },
    })
    assert.equal(result[1].duplicated, "element")
    assert.equal(result[2].duplicated, "element")
    assert.falsy(result[3].prefix_count)
  end)

  it("should return a prefixed element if duplicated", function()
    config.setup({ options = { enforce_regular_tabs = false } })
    config.apply()

    local component = duplicates.component({
      current_highlights = { duplicate = "TestHighlight" },
      tab = Tabpage:new({
        path = "very_long_directory_name/test/dir_a/result.txt",
        buf = 1,
        buffers = { 1 },
        id = 1,
        ordinal = 1,
        diagnostics = {},
        hidden = false,
        focusable = true,
        duplicated = true,
        prefix_count = 2,
      }),
    })

    assert.truthy(component.text)
    assert.is_equal(component.text, "dir_a/")

    component = duplicates.component({
      current_highlights = { duplicate = "TestHighlight" },
      tab = Tabpage:new({
        path = "very_long_directory_name/test/dir_a/result.txt",
        buf = 1,
        buffers = { 1 },
        id = 1,
        ordinal = 1,
        diagnostics = {},
        hidden = false,
        focusable = true,
        duplicated = true,
        prefix_count = 3,
      }),
    })

    assert.truthy(component.text)
    assert.is_equal(component.text, "test/dir_a/")
  end)

  it("should truncate a very long directory name", function()
    config.setup({ options = { enforce_regular_tabs = false, max_prefix_length = 10 } })
    config.apply()

    local component = duplicates.component({
      current_highlights = { duplicate = "TestHighlight" },
      tab = Tabpage:new({
        path = "very_long_directory_name/dir_a/result.txt",
        buf = 1,
        buffers = { 1 },
        id = 1,
        ordinal = 1,
        diagnostics = {},
        hidden = false,
        focusable = true,
        duplicated = true,
        prefix_count = 3,
      }),
    })

    assert.is_true(vim.api.nvim_strwidth(component.text) <= 10)
    assert.is_equal(component.text, "ver…/dir…/")
  end)
end)
