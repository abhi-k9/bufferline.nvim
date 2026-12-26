-- Opt-in integration only. The headless benchmarks and Plenary suite
-- never put the host on the runtime path or load its settings.
local api = vim.api
local config_root = assert(vim.env.BUFFERLINE_CONFIG_ROOT)
local root = assert(vim.env.BUFFERLINE_ROOT)
local menu = dofile(root .. "/tests/manual/ui_menu.lua")
for _, path in ipairs({
  config_root,
  root,
  assert(vim.env.BUFFERLINE_THEME),
  assert(vim.env.BUFFERLINE_ICONS),
}) do
  vim.opt.rtp:append(path)
end
assert(#api.nvim_list_uis() > 0, "an attached Neovim UI is required")
vim.g.config_local_file = false
vim.g.mapleader = " "
vim.o.swapfile, vim.o.hidden, vim.o.confirm, vim.o.mouse = false, true, false, "a"
vim.o.termguicolors = true
local settings = require("config.settings")
local phase = ...
local scoped = phase ~= "global"
settings.configure({
  ui = { icons = true, bufferline_diagnostic_cache = true },
  sessions = { global_buffers = not scoped },
})
if scoped then
  vim.opt.rtp:append(assert(vim.env.BUFFERLINE_SCOPE))
  require("scope").setup({})
end
require("nvim-web-devicons").setup({})
require("catppuccin").setup({})
vim.cmd.colorscheme("catppuccin-mocha")
local line = require("bufferline")

-- Re-read the host spec on each setup. It captures the current icon set.
local function setup()
  for _, spec in ipairs(dofile(config_root .. "/lua/plugins/ui.lua")) do
    if type(spec[1]) == "string" and spec[1]:match("/bufferline%.nvim$") then
      local opts = spec.opts()
      assert(opts.options.diagnostics_cache == true, "host did not enable the diagnostic cache")
      line.setup(opts)
      return spec, opts.options
    end
  end
  error("missing Bufferline spec in the host's lua/plugins/ui.lua")
end

local spec = setup()
local project = assert(vim.env.BUFFERLINE_PROBE_DIR)
local hidden_name = "hidden,[%]#pin.lua"
local function path(name) return vim.fn.fnamemodify(project .. "/" .. name, ":p") end

local function draw()
  vim.cmd.redraw()
  return _G.nvim_bufferline()
end
local function names()
  draw()
  local result = {}
  for _, element in ipairs(line.get_elements().elements) do
    result[#result + 1] = api.nvim_buf_get_name(element.id)
  end
  return result
end
local function new(name)
  local id = vim.fn.bufadd(path(name))
  vim.fn.bufload(id)
  vim.bo[id].buflisted = true
  return id
end
local function pin(id)
  assert(not line.is_pinned(id))
  line.toggle_pin(id)
  assert(line.is_pinned(id), "pinning failed")
end
local function find(name)
  local expected = path(name)
  for _, id in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_get_name(id) == expected then return id end
  end
end

local function comes_before(first, second)
  local positions = {}
  for index, filename in ipairs(names()) do
    positions[vim.fn.fnamemodify(filename, ":t")] = index
  end
  return assert(positions[first]) < assert(positions[second])
end

if phase == "save" then
  -- The Python runner starts a separate editor for restore. A pin saved here
  -- must be found by filename when Neovim assigns fresh buffer numbers.
  assert(vim.fn.writefile({ "-- hidden pin" }, path(hidden_name)) == 0)
  local a, hidden = new("alpha.lua"), new(hidden_name)
  local z = new("zulu.lua")
  api.nvim_set_current_buf(a)
  pin(hidden)
  draw()
  local first, last
  for index, element in ipairs(line.get_elements().elements) do
    if element.id == a then first = index end
    if element.id == z then last = index end
  end
  line.move_to(assert(first), assert(last))
  assert(comes_before("zulu.lua", "alpha.lua"), "manual order was not saved")
  local first_tab = api.nvim_get_current_tabpage()
  vim.cmd.tabnew()
  local second_tab = api.nvim_get_current_tabpage()
  local b = new("beta.lua")
  api.nvim_set_current_buf(b)
  -- Use the same pre-save and restore hook lists that the host gives
  -- AutoSession. Neither the AutoSession plugin nor its storage is needed.
  local session = dofile(config_root .. "/lua/plugins/session.lua").opts
  local function save(filename)
    for _, hook in ipairs(session.pre_save_cmds) do
      hook()
    end
    vim.cmd.mksession({ path(filename), bang = true })
    for _, hook in ipairs(session.save_complete_cmds or {}) do
      hook({ success = true })
    end
  end
  vim.o.sessionoptions = "buffers,globals,tabpages,winsize"
  save("session.vim")
  -- The public toggle acts only on listed targets. Return to the tab
  -- that owns the hidden buffer before changing its pin for session B.
  api.nvim_set_current_tabpage(first_tab)
  line.toggle_pin(hidden)
  assert(not line.is_pinned(hidden))
  api.nvim_set_current_tabpage(second_tab)
  pin(b)
  vim.g.BufferlinePositions = nil
  vim.g.BufferlineTabPositions = nil
  line.restore_order()
  save("session-b.vim")
  return { phase = phase, pins = vim.g.BufferlinePinnedBuffers }
elseif phase == "restore" then
  local hidden
  local session = dofile(config_root .. "/lua/plugins/session.lua").opts
  for _, filename in ipairs({ "session.vim", "session-b.vim", "session.vim" }) do
    for _, hook in ipairs(session.pre_restore_cmds or {}) do
      assert(hook(filename) ~= false, "restore was vetoed")
    end
    vim.cmd.source({ args = { path(filename) } })
    for _, hook in ipairs(session.post_restore_cmds) do
      hook()
    end
    hidden = assert(find(hidden_name), "scope did not recreate the hidden buffer")
    assert(line.is_pinned(hidden) == (filename == "session.vim"), "hidden scope pin did not follow session")
    assert(
      line.is_pinned(assert(find("beta.lua"))) == (filename == "session-b.vim"),
      "stale pin survived session switch"
    )
    local active_tab = api.nvim_get_current_tabpage()
    api.nvim_set_current_tabpage(api.nvim_list_tabpages()[1])
    assert(
      comes_before("zulu.lua", "alpha.lua") == (filename == "session.vim"),
      "saved order did not follow the session"
    )
    api.nvim_set_current_tabpage(active_tab)
  end
  assert(not vim.bo[hidden].buflisted, "hidden scope buffer became listed")
  api.nvim_set_current_tabpage(api.nvim_list_tabpages()[1])
  assert(names()[1] == path(hidden_name), "hidden pin did not sort first")
  return { phase = phase, visible = names(), pinned = line.is_pinned(hidden) }
end

local initial = api.nvim_get_current_buf()
assert(vim.fn.writefile({ "-- saved beta" }, path("beta.lua")) == 0)
local a, b, c = new("alpha.lua"), new("beta.lua"), new("gamma.lua")
api.nvim_set_current_buf(a)
if api.nvim_buf_get_name(initial) == "" then api.nvim_buf_delete(initial, { force = true }) end
pin(c)
assert(names()[1] == api.nvim_buf_get_name(c), "pin is not first")
line.go_to(1)
assert(api.nvim_get_current_buf() == c, "numeric navigation ignored visual order")
line.cycle(1)
assert(api.nvim_get_current_buf() == a, "cycle ignored visual order")
line.go_to(-1)
assert(api.nvim_get_current_buf() == b, "last navigation changed")
line.move(-1)
assert(names()[2] == api.nvim_buf_get_name(b), "manual ordering changed")
local letter
for _, item in ipairs(require("bufferline.state").components) do
  if item.id == a then letter = item.letter end
end
api.nvim_feedkeys(letter, "t", false)
line.pick()
assert(api.nvim_get_current_buf() == a, "letter pick failed")

local ns = api.nvim_create_namespace("fork-ui-probe")
local diagnostics = {}
for severity = 1, 4 do
  diagnostics[#diagnostics + 1] = { lnum = 0, col = 0, severity = severity, message = "probe" }
end
vim.diagnostic.config({ virtual_text = false, signs = false, underline = false })
local function counts()
  draw()
  for _, item in ipairs(require("bufferline.state").components) do
    if item.id == a then return item.diagnostics end
  end
  error("missing diagnostic target")
end

vim.diagnostic.set(ns, a, diagnostics)
local summary = counts()
assert(vim.deep_equal(summary.errors, { error = 1, warning = 1, info = 1, hint = 1 }))
assert(counts() == summary, "unchanged redraw rebuilt the cached summary")
vim.diagnostic.enable(false, { bufnr = a, ns_id = ns })
assert(counts().count == 0, "disabled diagnostics stayed visible")
vim.diagnostic.enable(true, { bufnr = a, ns_id = ns })
assert(counts().count == 4, "re-enabled diagnostics are missing")
vim.diagnostic.reset(ns, a)
assert(counts().count == 0, "diagnostic reset was missed")
vim.diagnostic.set(ns, a, diagnostics)
assert(vim.deep_equal(counts().errors, summary.errors))

-- Follow the host mapping for the active buffer and the public close API.
local edits = "keep these unsaved edits"
api.nvim_buf_set_lines(a, 0, -1, false, { edits })
menu.keyboard(spec)
menu.dismiss(a)
assert(api.nvim_get_current_buf() == a, "keyboard menu changed focus")
assert(line.close(a) ~= false, "configured close callback failed")
assert(
  api.nvim_buf_is_valid(a) and vim.bo[a].modified and api.nvim_buf_get_lines(a, 0, 1, false)[1] == edits,
  "close discarded edits"
)

-- Use screen cells, since a UTF-8 byte index would miss the click target
-- after wide icons. Recompute the position after the first click redraws.
local function column(label)
  vim.cmd("redraw!")
  local row = {}
  for col = 1, vim.o.columns do
    row[col] = vim.fn.screenstring(1, col)
    if col >= #label and table.concat(row, "", col - #label + 1, col) == label then return col - #label end
  end
  error(label .. " is absent from the rendered tabline: " .. table.concat(row))
end

function _G.bufferline_right_click_column()
  assert(api.nvim_get_current_buf() == b, "left click did not select beta")
  return column("alpha.lua")
end

function _G.finish_bufferline_ui_probe()
  menu.dismiss(a)
  assert(api.nvim_get_current_buf() == b, "right click changed the active buffer")

  -- Reopening the same path should produce a single accepted entry.
  api.nvim_set_current_buf(a)
  assert(line.close(b) ~= false and not find("beta.lua"), "clean buffer did not close")
  b = new("beta.lua")
  assert(api.nvim_buf_get_lines(b, 0, 1, false)[1] == "-- saved beta", "reopen lost the saved text")
  assert(vim.fn.count(names(), api.nvim_buf_get_name(b)) == 1, "reopened file missing or duplicated")

  -- Splitting one buffer should not duplicate its entry. Keep the split
  -- open while the sidebar is measured, then restore the starting window.
  local editor = api.nvim_get_current_win()
  vim.cmd.vsplit()
  local split = api.nvim_get_current_win()
  assert(vim.fn.count(names(), path("alpha.lua")) == 1, "split duplicated a buffer")
  api.nvim_set_current_buf(b)
  assert(api.nvim_win_get_buf(editor) == a and vim.bo[a].modified)

  -- Model Neo-tree's filetype/window boundary with the real configured offset.
  vim.cmd("topleft vnew")
  local panel = api.nvim_get_current_win()
  vim.bo.filetype = "neo-tree"
  api.nvim_win_set_width(panel, 24)
  draw()
  assert(require("bufferline.state").left_offset_size >= 24, "Neo-tree offset missing")
  api.nvim_win_close(panel, true)
  api.nvim_win_close(split, false)
  assert(api.nvim_get_current_win() == editor and api.nvim_get_current_buf() == a)

  local themes, previous = {}, nil
  for _, flavour in ipairs({ "latte", "frappe", "macchiato", "mocha" }) do
    vim.cmd.colorscheme("catppuccin-" .. flavour)
    local text = draw()
    local selected = api.nvim_get_hl(0, { name = "BufferLineBufferSelected", link = false })
    assert(#text > 0 and next(selected), "missing selected-buffer highlight")
    assert(not vim.deep_equal(previous, selected), "stale selected-buffer colors after switching to " .. flavour)
    previous = selected
    themes[#themes + 1] = flavour
  end
  settings.configure({ ui = { icons = false } })
  package.loaded["config.icons"] = nil
  local _, options = setup()
  assert(options.show_buffer_icons == false)
  assert(options.diagnostics_indicator(nil, nil, summary.errors) == "E 1 W 1 I 1 H 1")
  assert(vim.deep_equal(counts().errors, summary.errors), "repeated setup lost diagnostics")
  assert(line.is_pinned(c), "repeated setup lost the pin")

  local first_tab = api.nvim_get_current_tabpage()
  vim.cmd.tabnew()
  local other = new("other-tab.lua")
  api.nvim_set_current_buf(other)
  local other_names = names()
  assert(vim.tbl_contains(other_names, path("other-tab.lua")), "missing current tab buffer")
  for _, id in ipairs({ a, b, c }) do
    local shown = vim.tbl_contains(other_names, api.nvim_buf_get_name(id))
    assert(shown == not scoped and vim.bo[id].buflisted == shown, "wrong visibility for " .. id)
  end
  assert(line.is_pinned(c), "scope lost the hidden pin")
  api.nvim_set_current_tabpage(first_tab)
  local restored = names()
  assert(restored[1] == api.nvim_buf_get_name(c))
  assert(vim.tbl_contains(restored, path("other-tab.lua")) == not scoped)
  assert(vim.bo[a].modified and api.nvim_buf_get_lines(a, 0, 1, false)[1] == edits)
  local format = draw()
  assert(vim.o.columns == 48 and #names() >= 3, "narrow render lost navigation state")
  local active_name = vim.fn.fnamemodify(api.nvim_buf_get_name(0), ":t")
  local rendered = api.nvim_eval_statusline(format, { use_tabline = true }).str
  assert(active_name ~= "" and rendered:find(active_name, 1, true), "narrow render lost the active filename")
  return {
    phase = phase,
    themes = themes,
    visible = names(),
    diagnostics = summary,
    mouse_menu = true,
    left_click = true,
    reopened = true,
    keyboard_menu = true,
    dirty_preserved = true,
  }
end
return { mouse_probe = true, column = column("beta.lua"), target = b }
