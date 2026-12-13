local api = vim.api
local line = require("bufferline")

describe("close target identity", function()
  after_each(function()
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
  end)

  it("closes other tabs by handle after a move and subsequent renumbering", function()
    line.setup({ options = { mode = "tabs" } })
    vim.cmd.tabnew()
    vim.cmd.tabnew()
    local keep = api.nvim_get_current_tabpage()
    vim.cmd("tabmove 0")
    _G.nvim_bufferline()
    line.close_others()
    assert.same({ keep }, api.nvim_list_tabpages())
  end)

  it("ignores the default close action on the final tab", function()
    line.setup({ options = { mode = "tabs" } })
    local keep = api.nvim_get_current_tabpage()
    ___bufferline_private.handle_close(keep)
    assert.same({ keep }, api.nvim_list_tabpages())
  end)

  it("preserves the pin and edits when the configured close declines", function()
    line.setup({ options = { close_command = function() end } })
    local buf = api.nvim_get_current_buf()
    api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
    require("bufferline.groups").add_element("pinned", { id = buf })
    line.unpin_and_close(buf)
    assert.is_true(line.is_pinned(buf))
    assert.same({ "unsaved" }, api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("releases a pin after the scheduled default close completes", function()
    line.setup({})
    vim.cmd.edit("close-target-test")
    local buf = api.nvim_get_current_buf()
    require("bufferline.groups").add_element("pinned", { id = buf })
    line.unpin_and_close(buf)
    assert.is_true(line.is_pinned(buf))
    assert.is_true(vim.wait(500, function() return not line.is_pinned(buf) end))
    assert.is_false(api.nvim_buf_is_loaded(buf))
    assert.equals("bufferline-pins-v1:[]", vim.g.BufferlinePinnedBuffers)
  end)

  it("skips a queued string command if its clicked buffer disappeared", function()
    line.setup({ options = { right_mouse_command = "let g:close_target_ran = %d" } })
    local buf = api.nvim_create_buf(true, false)
    vim.g.close_target_ran = nil
    ___bufferline_private.handle_click(buf, nil, "r")
    api.nvim_buf_delete(buf, {})
    local drained = false
    vim.schedule(function() drained = true end)
    assert.is_true(vim.wait(500, function() return drained end))
    assert.is_nil(vim.g.close_target_ran)
  end)
end)

describe("close policy", function()
  local notify = vim.notify
  local function drain()
    local done = false
    vim.schedule(function() done = true end)
    assert.is_true(vim.wait(500, function() return done end))
  end
  after_each(function()
    drain()
    vim.notify = notify
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
  end)

  it("preserves edits and pins for default mouse, group and bulk actions", function()
    vim.notify = function() end
    line.setup({})
    local draft = api.nvim_create_buf(true, false)
    api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved" })
    line.groups.add_element("pinned", { id = draft })
    nvim_bufferline()
    ___bufferline_private.handle_click(draft, 1, "r")
    ___bufferline_private.handle_close(draft)
    vim.cmd.BufferLineGroupClose("pinned")
    line.close_others()
    drain()
    assert.is_true(line.is_pinned(draft))
    assert.same({ "unsaved" }, api.nvim_buf_get_lines(draft, 0, -1, false))
    assert.is_true(vim.bo[draft].modified)
  end)

  it("routes right-click through a custom or disabled close and stops a failing batch", function()
    local calls, warnings = 0, 0
    vim.notify = function() warnings = warnings + 1 end
    line.setup({
      options = {
        close_command = function()
          calls = calls + 1
          error("refused")
        end,
      },
    })
    local b = api.nvim_create_buf(true, false)
    api.nvim_create_buf(true, false)
    nvim_bufferline()
    line.close_others()
    assert.equals(1, calls)
    ___bufferline_private.handle_click(b, 1, "r")
    assert.equals(2, calls)
    line.setup({ options = { close_command = false } })
    ___bufferline_private.handle_click(b, 1, "r")
    drain()
    assert.equals(2, warnings)
    assert.is_true(vim.bo[b].buflisted)
  end)

  it("uses the tab handle for the far-right close in tabs mode", function()
    vim.cmd.tabnew()
    local tab = api.nvim_get_current_tabpage()
    line.setup({ options = { mode = "tabs", close_command = false } })
    local raw = nvim_bufferline()
    assert.is_nil(raw:find("%999X", 1, true))
    assert.is_truthy(raw:find("%" .. tab .. "@v:lua.___bufferline_private.handle_close@", 1, true))
    ___bufferline_private.handle_click(tab, 1, "r")
    assert.is_true(api.nvim_tabpage_is_valid(tab))
  end)
end)
