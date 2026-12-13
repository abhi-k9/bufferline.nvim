local lazy = require("bufferline.lazy")
local ui = lazy.require("bufferline.ui") ---@module "bufferline.ui"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local state = lazy.require("bufferline.state") ---@module "bufferline.state"
local groups = lazy.require("bufferline.groups") ---@module "bufferline.groups"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local sorters = lazy.require("bufferline.sorters") ---@module "bufferline.sorters"
local buffers = lazy.require("bufferline.buffers") ---@module "bufferline.buffers"
local commands = lazy.require("bufferline.commands") ---@module "bufferline.commands"
local tabpages = lazy.require("bufferline.tabpages") ---@module "bufferline.tabpages"
local highlights = lazy.require("bufferline.highlights") ---@module "bufferline.highlights"
local hover = lazy.require("bufferline.hover") ---@module "bufferline.hover"

-- @v:lua@ in the tabline only supports global functions, so this is
-- the only way to add click handlers without autoloaded vimscript functions
_G.___bufferline_private = _G.___bufferline_private or {} -- to guard against reloads

local api = vim.api

-----------------------------------------------------------------------------//
--- API values
-----------------------------------------------------------------------------//
local M = {
  move = commands.move,
  move_to = commands.move_to,
  exec = commands.exec,
  go_to = commands.go_to,
  cycle = commands.cycle,
  sort_by = commands.sort_by,
  pick = commands.pick,
  toggle_pin = groups.toggle_pin,
  close = commands.close,
  is_pinned = groups.is_pinned,
  restore_pins = groups.restore_pins,
  close_with_pick = commands.close_with_pick,
  close_in_direction = commands.close_in_direction,
  rename_tab = commands.rename_tab,
  close_others = commands.close_others,
  unpin_and_close = commands.unpin_and_close,

  ---@deprecated
  pick_buffer = commands.pick,
  ---@deprecated
  go_to_buffer = commands.go_to,
  ---@deprecated
  sort_buffers_by = commands.sort_by,
  ---@deprecated
  close_buffer_with_pick = commands.close_with_pick,

  style_preset = config.STYLE_PRESETS,

  groups = groups,
}
-----------------------------------------------------------------------------//

--- @param listed_buffers? integer[]
--- @return bufferline.Component[]
--- @param buffers_snapshot? integer[]
local function collect(listed_buffers, buffers_snapshot)
  local is_tabline = config:is_tabline()
  local components = is_tabline and tabpages.get_components(state)
    or buffers.get_components(state, listed_buffers, buffers_snapshot)

  -- Insertion-based ordering needs the previous render to place newly opened buffers.
  -- Capture that order before state.set publishes the new one.
  local native_order = is_tabline and (state.manual_tab_order or config.options.sort_by == "tabs")
  local sorter = sorters.new({
    current_index = state.current_element_index,
    prev_components = state.components,
    -- Native tab order already comes from nvim_list_tabpages. Saved order
    -- contains buffer numbers, which may coincide with unrelated tab handles.
    custom_sort = not is_tabline and state.custom_sort or nil,
    sort_by = native_order and "none" or nil,
  })

  return not is_tabline and groups.render(components, sorter) or sorter(components)
end

--- @param listed_buffers? integer[]
--- @param buffers_snapshot? integer[]
--- @return string, bufferline.Segment[][]
local function bufferline(listed_buffers, buffers_snapshot)
  local is_tabline = config:is_tabline()
  local components = collect(listed_buffers, buffers_snapshot)
  -- Number labels and absolute jumps share the same focusable, unclipped list.
  state.set({ components = components })
  local frame = ui.new_frame()
  local active, current_idx = utils.find(function(component) return component.id == frame.current end, state.components)
  state.current_element_index = current_idx
  if state.is_picking then require("bufferline.pick").prioritize(state.components, current_idx) end
  for position, element in ipairs(state.components) do
    element.jump_position = position
    ui.element(state, element, frame)
  end
  -- The close button still depends on the tab count when indicators are off.
  -- Avoid fetching every tab's variables and windows just to count them.
  local tab_count = is_tabline and #components or utils.get_tab_count()
  local indicators = config.options.show_tab_indicators and tab_count > 1 and tabpages.get() or {}
  local tabline = ui.tabline(components, indicators, tab_count, active, frame)

  state.set({
    __components = components,
    rendered_tab = api.nvim_get_current_tabpage(),
    visible_components = tabline.visible_components,
    -- Hover positions are measured from the edges of the tabline.
    left_offset_size = tabline.left_offset_size,
    right_offset_size = tabline.right_offset_size,
  })
  return tabline.str, tabline.segments
end

--- Invalidate native diagnostic summaries after a producer used :noautocmd.
--- The next redraw re-reads Neovim without rebuilding pins or manual order.
function M.refresh_diagnostics()
  if config.options.diagnostics ~= "nvim_lsp" then return end
  require("bufferline.diagnostics").reset_native()
  ui.refresh()
end

--- Reapply the saved order after a session loader has created its buffers.
function M.restore_order()
  if not config.options.persist_buffer_sort then return end
  local ids = utils.restore_positions()
  state.custom_sort = ids and #ids > 0 and ids or nil
  ui.refresh()
end

--- Open an element using the user's vim.ui.select provider.
function M.select()
  -- A scope or group may have changed since Neovim last drew the tabline.
  commands.select(collect())
end

--- Get the last focusable order or take a live snapshot without rendering.
---@param opts? {refresh?: boolean}
function M.get_elements(opts) return commands.get_elements(opts and opts.refresh and collect() or state.components) end

--- Setup and visibility events can run while the tabline is hidden. Count on
--- demand there so opening a second buffer or tab can show the line again.
local function toggle_bufferline(listed_count)
  if not config.options.auto_toggle_bufferline then return end
  local show = config.options.always_show_bufferline
  if not show then
    local count = listed_count or (config:is_tabline() and utils.get_tab_count() or utils.get_buf_count())
    show = count > 1
  end
  local status = show and 2 or 0
  if vim.o.showtabline ~= status then vim.o.showtabline = status end
end

---@private
function _G.nvim_bufferline()
  -- Auto-hide counts every listed buffer. Pass the same snapshot to the renderer,
  -- which can then apply the user's filter without another query.
  local listed_buffers, buffers_snapshot
  if not config:is_tabline() then
    -- Native diagnostic counts include unlisted buffers. Keep the original
    -- inventory separate from the list passed to user filters.
    buffers_snapshot = api.nvim_list_bufs()
    listed_buffers = utils.get_valid_buffers(buffers_snapshot)
  end
  toggle_bufferline(listed_buffers and #listed_buffers)
  return bufferline(listed_buffers, buffers_snapshot)
end

---@param conf bufferline.Config
local function setup_autocommands(conf)
  local BUFFERLINE_GROUP = "BufferlineCmds"
  local options = conf.options
  api.nvim_create_augroup(BUFFERLINE_GROUP, { clear = true })
  api.nvim_create_autocmd("ColorScheme", {
    pattern = "*",
    group = BUFFERLINE_GROUP,
    callback = function()
      highlights.reset_caches()
      highlights.set_all(config.update_highlights())
    end,
  })
  if not options or vim.tbl_isempty(options) then return end
  if options.diagnostics == "nvim_lsp" and options.diagnostics_cache then
    -- Cache invalidation must also run when manual order persistence is off.
    api.nvim_create_autocmd("SessionLoadPost", {
      group = BUFFERLINE_GROUP,
      callback = M.refresh_diagnostics,
    })
    -- A silent batch may start and finish between two redraws. Drop the
    -- index when notifications resume, preserving any frozen insert snapshot.
    api.nvim_create_autocmd("OptionSet", {
      group = BUFFERLINE_GROUP,
      pattern = "eventignore",
      callback = function()
        local cache = package.loaded["bufferline.diagnostic_cache"]
        if cache and cache.events_ignored(vim.v.option_old) then
          cache.reset()
          ui.refresh()
        end
      end,
    })
  end
  if options.persist_buffer_sort then
    -- Clear the old order before the next session restores its globals.
    api.nvim_create_autocmd("SessionLoadPre", {
      group = BUFFERLINE_GROUP,
      callback = function() vim.g[require("bufferline.constants").positions_key] = nil end,
    })
    api.nvim_create_autocmd("SessionLoadPost", {
      group = BUFFERLINE_GROUP,
      callback = M.restore_order,
    })
  end
  if not options.always_show_bufferline then
    -- toggle tabline
    api.nvim_create_autocmd({ "BufAdd", "TabEnter" }, {
      pattern = "*",
      group = BUFFERLINE_GROUP,
      callback = function(event)
        -- Scope can relist hundreds of buffers at once. Adding another
        -- cannot hide a visible line. TabEnter still checks the final count.
        if event.event == "BufAdd" and vim.o.showtabline == 2 then return end
        toggle_bufferline()
      end,
    })
  end

  api.nvim_create_autocmd("BufRead", {
    group = BUFFERLINE_GROUP,
    pattern = "*",
    once = true,
    callback = function() vim.schedule(groups.handle_group_enter) end,
  })

  api.nvim_create_autocmd("BufEnter", {
    group = BUFFERLINE_GROUP,
    pattern = "*",
    callback = function() groups.handle_group_enter() end,
  })

  api.nvim_create_autocmd("User", {
    group = BUFFERLINE_GROUP,
    pattern = "BufferLineHoverOver",
    callback = function(args) ui.on_hover_over(args.buf, args.data) end,
  })

  api.nvim_create_autocmd("User", {
    group = BUFFERLINE_GROUP,
    pattern = "BufferLineHoverOut",
    callback = ui.on_hover_out,
  })
end

local function command(name, cmd, opts) api.nvim_create_user_command(name, cmd, opts or {}) end

local function setup_commands()
  command("BufferLinePick", function() M.pick() end)
  command("BufferLineSelect", function() M.select() end)
  command("BufferLinePickClose", function() M.close_with_pick() end)
  command("BufferLineCycleNext", function() M.cycle(1) end)
  command("BufferLineCyclePrev", function() M.cycle(-1) end)
  command("BufferLineCloseRight", function() M.close_in_direction("right") end)
  command("BufferLineCloseLeft", function() M.close_in_direction("left") end)
  command("BufferLineCloseOthers", function() M.close_others() end)
  command("BufferLineMoveNext", function() M.move(1) end)
  command("BufferLineMovePrev", function() M.move(-1) end)
  command("BufferLineSortByExtension", function() M.sort_by("extension") end)
  command("BufferLineSortByDirectory", function() M.sort_by("directory") end)
  command("BufferLineSortByRelativeDirectory", function() M.sort_by("relative_directory") end)
  command("BufferLineSortByTabs", function() M.sort_by("tabs") end)
  command("BufferLineGoToBuffer", function(opts) M.go_to(opts.args, true) end, { nargs = 1 })
  command("BufferLineTogglePin", function() M.toggle_pin() end, { nargs = 0 })
  command("BufferLineTabRename", function(opts) M.rename_tab(opts.fargs) end, { nargs = "*" })
  command("BufferLineGroupClose", function(opts) groups.action(opts.args, "close") end, {
    nargs = 1,
    complete = groups.complete,
  })
  command("BufferLineGroupToggle", function(opts) groups.action(opts.args, "toggle") end, {
    nargs = 1,
    complete = groups.complete,
  })
end

-- Keep one handler object across setup calls. Its identity tells us whether
-- disabling event-driven redraws can safely release this slot.
local diagnostic_handler = {
  show = function() ui.refresh() end,
  hide = function() ui.refresh() end,
}

local function setup_diagnostic_handler(preferences)
  local handlers = vim.diagnostic.handlers
  local opts = preferences.options
  if opts.diagnostics == "nvim_lsp" and opts.diagnostics_update_on_event then
    if handlers.bufferline == nil then handlers.bufferline = diagnostic_handler end
  elseif handlers.bufferline == diagnostic_handler then
    handlers.bufferline = nil
  end
end

---@param conf bufferline.UserConfig?
function M.setup(conf)
  conf = conf or {}
  -- No command should see entries, hover targets or indices from a previous
  -- mode while waiting for Neovim to evaluate the new tabline expression.
  state.reset_render()
  config.setup(conf)
  groups.setup(conf) -- Groups must be set up before the config is applied
  local preferences = config.apply()
  require("bufferline.diagnostics").setup(preferences.options.diagnostics)
  -- on loading (and reloading) the plugin's config reset all the highlights
  highlights.reset_caches()
  highlights.set_all(preferences)
  hover.setup(preferences)
  setup_commands()
  setup_autocommands(preferences)
  setup_diagnostic_handler(preferences)
  vim.o.tabline = "%!v:lua.nvim_bufferline()"
  toggle_bufferline()
end

return M
