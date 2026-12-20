-- Exercise the documented Bash entry points in an empty checkout. These
-- cases must never need a network connection or start another test suite.
describe("test scripts", function()
  local root
  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/scripts", "p")
    for _, script in ipairs({ "bootstrap-tests.sh", "test.sh" }) do
      local path = "scripts/" .. script
      vim.fn.writefile(vim.fn.readfile(path), root .. "/" .. path)
    end
  end)
  after_each(function() vim.fn.delete(root, "rf") end)

  local function run(script, path)
    return vim
      .system({ "bash", "scripts/" .. script, path }, {
        cwd = root,
        env = { PATH = root .. ":" .. vim.env.PATH },
        text = true,
      })
      :wait()
  end

  it("rejects missing files and empty test directories", function()
    for _, path in ipairs({ "missing_spec.lua", "scripts" }) do
      local result = run("test.sh", path)
      assert.equals(1, result.code)
      assert.is_truthy(result.stderr:find("No test specs found", 1, true))
    end
  end)

  it("can retry interrupted downloads without replacing an existing directory", function()
    local target = root .. "/.tests/site/pack/deps/start/plenary.nvim"
    vim.fn.writefile({ "#!/bin/sh", "exit 77" }, root .. "/timeout")
    vim.fn.setfperm(root .. "/timeout", "rwx------")
    for _ = 1, 2 do
      assert.equals(77, run("bootstrap-tests.sh").code)
      assert.is_nil(vim.uv.fs_stat(target))
    end
    vim.fn.mkdir(target, "p")
    vim.fn.writefile({ "existing" }, target .. "/keep")
    assert.equals(1, run("bootstrap-tests.sh").code)
    assert.same({ "existing" }, vim.fn.readfile(target .. "/keep"))
  end)
end)
