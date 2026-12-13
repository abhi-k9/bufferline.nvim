local api, diag = vim.api, vim.diagnostic
local line = require("bufferline")
local state = require("bufferline.state")
local ns = api.nvim_create_namespace("bufferline-lifecycle")
local extra = api.nvim_create_namespace("bufferline-lifecycle-extra")

local function publish(source, buf, count, severity)
  local items = {}
  for i = 1, count do
    items[i] = { lnum = 0, col = 0, severity = severity, message = tostring(i) }
  end
  diag.set(source, buf, items)
end

local function setup(cache)
  line.setup({
    options = {
      diagnostics = "nvim_lsp",
      diagnostics_cache = cache,
      show_buffer_icons = false,
      persist_buffer_sort = false,
      diagnostics_indicator = function(n, level) return level .. n end,
    },
  })
end

describe("diagnostic redraw lifecycle", function()
  before_each(function() diag.config({ signs = false, underline = false, virtual_text = false }) end)

  after_each(function()
    diag.enable(true)
    diag.enable(true, { ns_id = extra })
    diag.reset(ns)
    diag.reset(extra)
    vim.cmd("silent! %bwipeout!")
    line.setup({})
  end)

  it("reconciles diagnostics after session loaders suppress change events", function()
    local id = api.nvim_get_current_buf()
    setup(true)
    publish(ns, id, 2, 1)
    assert.is_truthy(nvim_bufferline():find("error2", 1, true))
    api.nvim_exec_autocmds("SessionLoadPre", {})
    -- A session can reuse a buffer ID and its producers can change under
    -- eventignore. No subsequent DiagnosticChanged is guaranteed.
    local ignored = vim.o.eventignore
    vim.o.eventignore = "DiagnosticChanged"
    local ok, err = pcall(publish, ns, id, 3, 2)
    vim.o.eventignore = ignored
    assert(ok, err)
    api.nvim_exec_autocmds("SessionLoadPost", {})
    assert.is_truthy(nvim_bufferline():find("warning3", 1, true))
  end)

  it("reseeds even when diagnostic events are suppressed between frames", function()
    -- Plenary runs this file before VimEnter, when Neovim skips OptionSet.
    -- A -l process exercises real option notifications after startup.
    local cmd =
      { vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l", "tests/manual/diagnostic_events.lua", "." }
    local result = vim.system(cmd, { text = true }):wait(5000)
    assert.equals(0, result.code, result.stderr)
  end)

  it("lets a silent producer invalidate native counts without resetting navigation", function()
    local id = api.nvim_get_current_buf()
    setup(true)
    api.nvim_buf_set_name(id, vim.fn.tempname())
    line.toggle_pin(id)
    publish(ns, id, 1, 1)
    assert.is_truthy(nvim_bufferline():find("error1", 1, true))
    -- A nested producer can suppress OptionSet as well as DiagnosticChanged.
    -- Simulate that missing notification without relying on startup timing.
    vim.cmd(("noautocmd lua vim.diagnostic.set(%d, %d, {{lnum=0, col=0, severity=2, message='new'}})"):format(ns, id))
    line.refresh_diagnostics()
    assert.is_truthy(nvim_bufferline():find("warning1", 1, true))
    assert.is_true(line.is_pinned(id))
  end)

  it("counts dense sources exactly and falls back for incomplete inventories", function()
    local first, second = api.nvim_get_current_buf(), api.nvim_create_buf(false, false)
    publish(ns, first, 4100, 3)
    publish(extra, first, 2, 2)
    publish(extra, second, 3, 1)
    local cache = require("bufferline.diagnostic_cache")
    local read, calls = diag.get, 0
    diag.get = function(...)
      calls = calls + 1
      return read(...)
    end
    local ok, err = pcall(function()
      local live = cache.scan()
      assert.equals(0, calls)
      assert.same({ count = 4102, level = "warning", errors = { info = 4100, warning = 2 } }, live[first])
      assert.equals(3, live[second].count)
      assert.same(live, cache.scan({ first }))
      assert.equals(1, calls)
    end)
    diag.get = read
    assert(ok, err)
  end)

  it("matches live redraws across source changes, resets, deletion and ID replacement", function()
    local id = api.nvim_get_current_buf()
    local path = vim.fn.tempname()
    api.nvim_buf_set_name(id, path)
    local function frames(cached)
      setup(cached)
      local snapshots = {}
      local function check(count, level)
        local raw = nvim_bufferline()
        local summary = state.components[1].diagnostics
        assert.equals(count, summary.count)
        assert.equals(level, summary.level)
        snapshots[#snapshots + 1] = raw
      end
      publish(ns, id, 4100, 2)
      check(4100, "warning")
      publish(extra, id, 4, 1)
      check(4104, "error")
      diag.enable(false, { ns_id = extra, bufnr = id })
      check(4100, "warning")
      diag.enable(true, { ns_id = extra, bufnr = id })
      check(4104, "error")
      diag.enable(false)
      check(0)
      diag.enable(true)
      check(4104, "error")
      diag.reset(ns)
      check(4, "error")
      diag.reset(nil, id)
      check(0)
      return snapshots
    end
    local live = frames(false)
    assert.same(live, frames(true))
    publish(ns, id, 1, 1)
    nvim_bufferline()
    api.nvim_buf_delete(id, { force = true })
    local replacement = api.nvim_get_current_buf()
    api.nvim_buf_set_name(replacement, path)
    nvim_bufferline()
    assert.are_not.equal(id, replacement)
    assert.equals(0, state.components[1].diagnostics.count)
    assert.is_nil(rawget(require("bufferline.diagnostic_cache").get(), id))
  end)

  it("releases clipped rendering state while retaining navigation and picker data", function()
    for _ = 1, 30 do
      api.nvim_create_buf(true, false)
    end
    setup(true)
    nvim_bufferline()
    assert.is_true(#state.visible_components < #state.components)
    for index, item in ipairs(state.components) do
      assert.equals(index, item.jump_position)
      if not vim.tbl_contains(state.visible_components, item) then assert.is_nil(rawget(item, "component")) end
      assert.is_nil(rawget(item, "render_compact"))
    end
    line.go_to(30, true)
    assert.equals(state.components[30].id, api.nvim_get_current_buf())
  end)

  it("preserves jump positions and click IDs while scrolling past diagnostic badges", function()
    local ids, calls, clicks = { api.nvim_get_current_buf() }, {}, {}
    local original_width = vim.o.columns
    vim.o.columns = 120
    for i = 1, 24 do
      local id = ids[i] or api.nvim_create_buf(true, false)
      ids[i] = id
      api.nvim_buf_set_name(id, ("scope/%d/file-%d.lua"):format(i, i))
      publish(ns, id, i, 1)
    end
    local function click(id) table.insert(clicks, id) end
    line.setup({
      options = {
        show_buffer_icons = false,
        diagnostics = "nvim_lsp",
        diagnostics_cache = true,
        left_mouse_command = click,
        close_command = click,
        custom_areas = { left = function() return { { text = "界" } } end },
        diagnostics_indicator = function(count, _, _, ctx)
          local id = ctx.buffer.id
          calls[id] = (calls[id] or 0) + 1
          return "E" .. count
        end,
      },
    })
    line.toggle_pin(ids[24])
    for _, focus in ipairs({ 1, 12, 24, 23 }) do
      api.nvim_set_current_buf(ids[focus])
      calls = {}
      local raw = nvim_bufferline()
      assert.equals(ids[24], state.components[1].id)
      assert.is_true(state.left_offset_size >= 2)
      for _, id in ipairs(ids) do
        assert.equals(1, calls[id])
      end
      local targets = {}
      clicks = {}
      for id, action in raw:gmatch("%%(%d+)@v:lua.___bufferline_private%.(handle_%a+)@") do
        ___bufferline_private[action](tonumber(id), 1, "l")
      end
      for _, item in ipairs(state.visible_components) do
        assert.equals(item, state.components[item.jump_position])
        assert.is_truthy(raw:find("BufferLineError", 1, true))
        targets[#targets + 1] = item.id
        targets[#targets + 1] = item.id
      end
      assert.is_true(#targets > 0)
      assert.same(targets, clicks)
    end
    vim.o.columns = original_width
  end)
end)
