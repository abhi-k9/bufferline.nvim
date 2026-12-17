-- Run the optional probe's keyboard path with a synthetic plugin spec.
-- This test needs neither a host module nor Python, Lazy or an attached UI.
local api = vim.api
local menu = dofile("tests/manual/ui_menu.lua")

describe("manual UI menu probe", function()
  local leader, target

  before_each(function()
    leader = vim.g.mapleader
    vim.g.mapleader = ","
    target = api.nvim_create_buf(true, false)
    api.nvim_buf_set_name(target, "a,[%]#file.lua")
    api.nvim_set_current_buf(target)
  end)

  after_each(function()
    pcall(vim.keymap.del, "n", "<leader>bm")
    vim.g.mapleader = leader
    vim.cmd("silent! %bwipeout!")
  end)

  local function popup(name)
    local buf = api.nvim_create_buf(false, true)
    local win = api.nvim_open_win(buf, true, {
      relative = "editor",
      row = 1,
      col = 1,
      width = 30,
      height = 2,
      border = "single",
      title = name,
    })
    vim.keymap.set("n", "q", function() api.nvim_win_close(win, true) end, { buffer = buf })
  end

  it("dispatches the normal-mode shortcut and dismisses the correct menu", function()
    local calls = 0
    local function open()
      calls = calls + 1
      popup(vim.fn.fnamemodify(api.nvim_buf_get_name(0), ":t"))
    end
    menu.keyboard({ keys = {
      { "<leader>bm", "ignored", mode = "v" },
      { "<leader>bm", open },
    } })
    menu.dismiss(target)
    assert.equals(1, calls)
    assert.equals(target, api.nvim_get_current_buf())
  end)

  it("reports a missing mapping even when the mouse action exists", function()
    local ok, err = pcall(menu.keyboard, { keys = {}, opts = { options = { right_mouse_command = function() end } } })
    assert.is_false(ok)
    assert.is_truthy(err:find("<leader>bm", 1, true))
  end)

  it("rejects a menu for a different buffer", function()
    popup("wrong.lua")
    assert.has_error(function() menu.dismiss(target) end)
    api.nvim_win_close(0, true)
  end)
end)
