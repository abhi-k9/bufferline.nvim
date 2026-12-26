-- Run for each checkout from the same cwd, then compare the two stdout files.
-- nvim --headless -u NONE -i NONE -l tests/manual/redraw_parity.lua <checkout>
vim.opt.rtp:prepend(assert(arg[1]))
vim.o.columns = 120
vim.o.swapfile = false
local api = vim.api
local line = require("bufferline")
local state = require("bufferline.state")
local sep = require("bufferline.utils").path_sep
local a = api.nvim_get_current_buf()
local only_first = false
local function setup(mode)
  line.setup({
    options = {
      mode = mode,
      always_show_bufferline = false,
      tab_size = 8,
      show_buffer_icons = false,
      show_buffer_close_icons = false,
      duplicates_across_groups = false,
      custom_filter = function(id) return not only_first or id == a end,
      numbers = function(opts) return "[" .. opts.jump_position .. "]" end,
    },
  })
end

local snapshots = {}
-- Record the raw format string, including invisible click and highlight codes.
-- Then follow each displayed jump label to verify its target in the editor.
local function check(stage, ids, depths, visibility, mode)
  local rendered = nvim_bufferline()
  snapshots[#snapshots + 1] = { stage, rendered }
  assert(vim.o.showtabline == visibility, stage)
  assert(#state.components == #ids, stage)
  local tabs = mode == "tabs"
  local current = tabs and api.nvim_get_current_tabpage or api.nvim_get_current_buf
  local restore = tabs and api.nvim_set_current_tabpage or api.nvim_set_current_buf
  local original = current()
  for index, id in ipairs(ids) do
    local item = state.components[index]
    assert(item.id == id and item.jump_position == index, stage)
    local depth = item.prefix_count or 0
    assert(
      depth == depths[index],
      ("%s expected depth %d for %s, got %d"):format(stage, depths[index], item.path, depth)
    )
    assert(rendered:find("[" .. index .. "]", 1, true), stage)
    vim.cmd.BufferLineGoToBuffer(tostring(index))
    assert(current() == id, stage)
  end
  restore(original)
  return rendered
end

setup("buffers")
api.nvim_buf_set_name(a, "a/src/init.lua")
check("one listed", { a }, { 0 }, 0)
local b = api.nvim_create_buf(true, false)
api.nvim_buf_set_name(b, "b/src/init.lua")
local two = check("two listed", { a, b }, { 3, 3 }, 2)
for _, directory in ipairs({ "a", "b" }) do
  assert(two:find(directory .. sep .. "src" .. sep, 1, true))
end
only_first = true
check("two listed, one filtered", { a }, { 0 }, 2)
only_first = false

api.nvim_buf_set_name(b, "b/src/renamed.lua")
local renamed = check("rename", { a, b }, { 0, 0 }, 2)
assert(renamed:find("renamed.lua", 1, true))
assert(not renamed:find("src" .. sep, 1, true))
api.nvim_buf_set_name(b, "b/src/init.lua")
check("rename back", { a, b }, { 3, 3 }, 2)

local c = api.nvim_create_buf(true, false)
api.nvim_buf_set_name(c, "third.lua")
local first_tab = api.nvim_get_current_tabpage()
vim.cmd("tab sbuffer " .. c)
local second_tab = api.nvim_get_current_tabpage()
vim.bo[b].buflisted = false
check("second tab scope", { a, c }, { 0, 0 }, 2)
setup("tabs")
check("tab mode", { first_tab, second_tab }, { 0, 0 }, 2, "tabs")
setup("buffers")
api.nvim_set_current_tabpage(first_tab)
vim.bo[b].buflisted = true
api.nvim_set_current_buf(b)
check("first tab scope", { a, b, c }, { 3, 3, 0 }, 2)
vim.cmd.BufferLineTogglePin()
check("pin", { b, a, c }, { 0, 0, 0 }, 2)
line.move_to(2, 3)
check("manual reorder", { b, c, a }, { 0, 0, 0 }, 2)
vim.cmd.BufferLineTogglePin()
check("unpin", { b, c, a }, { 3, 0, 3 }, 2)
api.nvim_set_current_buf(a)
vim.bo[b].buflisted, vim.bo[c].buflisted = false, false
check("one listed again", { a }, { 0 }, 0)
io.write(vim.json.encode(snapshots), "\n")

-- Keep the cross-revision snapshots above comparable. Exercise shared
-- orders separately on all native CI runners, including Windows paths.
if line.save_order and vim.fn.exists("##SessionWritePre") == 1 then
  vim.bo[b].buflisted, vim.bo[c].buflisted = true, true
  line.setup({ options = { tab_local_order = true, show_buffer_icons = false } })
  line.move_to(2, 3)
  api.nvim_set_current_tabpage(second_tab)
  line.move_to(1, 2)
  vim.cmd("tabmove 0")
  api.nvim_exec_autocmds("SessionWritePre", {})
  local saved = assert(vim.g.BufferlineTabPositions)
  api.nvim_exec_autocmds("SessionLoadPre", {})
  vim.g.BufferlineTabPositions = saved
  api.nvim_exec_autocmds("SessionLoadPost", {})
  for _, pair in ipairs({ { first_tab, c }, { second_tab, a } }) do
    api.nvim_set_current_tabpage(pair[1])
    line.go_to(2, true)
    assert(api.nvim_get_current_buf() == pair[2])
  end
end
