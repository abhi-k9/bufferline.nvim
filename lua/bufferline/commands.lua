---------------------------------------------------------------------------//
-- User commands
---------------------------------------------------------------------------//
local lazy = require("bufferline.lazy")
local ui = lazy.require("bufferline.ui") ---@module "bufferline.ui"
local state = lazy.require("bufferline.state") ---@module "bufferline.state"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local groups = lazy.require("bufferline.groups") ---@module "bufferline.groups"
local sorters = lazy.require("bufferline.sorters") ---@module "bufferline.sorters"
local pick = lazy.require("bufferline.pick") ---@module "bufferline.pick"
local tabpage = lazy.require("bufferline.tabpages") ---@module "bufferline.tabpages"

local M = {}

local fmt = string.format
local api = vim.api

--- Open a stored buffer number or tabpage handle. Its position on screen may
--- have changed since the caller selected it.
---@param id number
local function open_element(id)
  if config:is_tabline() then
    if api.nvim_tabpage_is_valid(id) then api.nvim_set_current_tabpage(id) end
  elseif api.nvim_buf_is_valid(id) then
    api.nvim_set_current_buf(id)
  end
end

---Get the current element i.e. tab or buffer
---@return number
local function get_current_element()
  if config:is_tabline() then return api.nvim_get_current_tabpage() end
  return api.nvim_get_current_buf()
end

---Handle a user "command" which can be a string or a function
---@param command string|function
---@param id number
---@param after? function
local function handle_user_command(command, id, after)
  if not command or command == "" then return end
  if type(command) == "function" then
    command(id)
    if after then after() end
  elseif type(command) == "string" then
    -- Defer Ex commands until Neovim has finished handling the click. A
    -- subsequent setup may have replaced the action or the target's mode.
    local options = config.options
    local listed = config:is_bufferline() and api.nvim_buf_is_valid(id) and vim.bo[id].buflisted
    local is_valid = config:is_tabline() and api.nvim_tabpage_is_valid or api.nvim_buf_is_valid
    vim.schedule(function()
      if config.options ~= options or not is_valid(id) then return end
      if listed and not vim.bo[id].buflisted then return end
      vim.cmd(fmt(command, id))
      if after then after() end
      ui.refresh()
    end)
  end
end

---@param position number
local function handle_group_click(position)
  groups.toggle_hidden(position)
  ui.refresh()
end

---@param id number
local function handle_close(id)
  local options = config.options
  local close = options.close_command
  handle_user_command(close, id)
end

---@param id number
function M.handle_win_click(id)
  local win_id = vim.fn.bufwinid(id)
  vim.fn.win_gotoid(win_id)
end

local cmds = {
  r = "right_mouse_command",
  l = "left_mouse_command",
  m = "middle_mouse_command",
}
---Handler for each type of mouse click
---@param id number
---@param button string
local function handle_click(id, _, button)
  local options = config.options
  if id then handle_user_command(options[cmds[button]], id) end
end

---Call func with the entry at a one-based viewport position and the visible list.
---@param index number
---@param func fun(element: bufferline.Component, visible: bufferline.Component[])
function M.exec(index, func)
  local target = state.visible_components[index]
  if target and type(func) == "function" then func(target, state.visible_components) end
end

function M.pick() pick.choose_then(open_element) end

function M.select()
  local tab_mode = config:is_tabline()
  local items, counts = {}, {}
  -- Include clipped and collapsed entries. as_element() skips group markers.
  for _, component in ipairs(state.__components) do
    local element = component:as_element()
    if element then
      items[#items + 1] = element
      counts[element.name] = (counts[element.name] or 0) + 1
    end
  end
  if #items == 0 then return end
  vim.ui.select(items, {
    prompt = tab_mode and "Select tabpage" or "Select buffer",
    kind = tab_mode and "bufferline_tabpage" or "bufferline_buffer",
    format_item = function(item)
      local label = item.name
      if counts[item.name] > 1 then
        if tab_mode and api.nvim_tabpage_is_valid(item.id) then
          label = label .. " [tab " .. api.nvim_tabpage_get_number(item.id) .. "]"
        end
        local directory = item.path ~= "" and vim.fn.fnamemodify(item.path, ":~:.:h")
        if directory then label = label .. " — " .. directory end
      end
      if not tab_mode and groups.is_pinned(item.id) then label = label .. " [pinned]" end
      if item.modified then label = label .. " [modified]" end
      return label
    end,
  }, function(item)
    -- The picker can stay open while the target disappears or setup changes mode.
    if not item or tab_mode ~= config:is_tabline() then return end
    if tab_mode or (api.nvim_buf_is_valid(item.id) and vim.bo[item.id].buflisted) then open_element(item.id) end
  end)
end

function M.close_with_pick()
  pick.choose_then(function(id) handle_close(id) end)
end

function M.unpin_and_close(id)
  local target = id or get_current_element()
  if config:is_tabline() then return handle_close(target) end
  if not api.nvim_buf_is_valid(target) then return end
  if not api.nvim_buf_is_loaded(target) and not vim.bo[target].buflisted then return handle_close(target) end
  handle_user_command(config.options.close_command, target, function()
    -- Wipes already release membership. :bdelete can leave a valid, unloaded buffer.
    if api.nvim_buf_is_valid(target) and not api.nvim_buf_is_loaded(target) and not vim.bo[target].buflisted then
      groups.remove_id_from_manual_groupings(target)
    end
  end)
end

---Jump by viewport position, or by full jump order when absolute is true.
---A missing position (including -1) selects the last entry in that list.
---@param num number|string
---@param absolute boolean?
function M.go_to(num, absolute)
  num = type(num) == "string" and tonumber(num) or num
  local list = absolute and state.components or state.visible_components
  local element = list[num]
  if num == -1 or not element then element = list[#list] end

  if element then open_element(element.id) end
end

---@param current_state bufferline.State
---@param opts table?
---@return number?
---@return bufferline.TabElement?
function M.get_current_element_index(current_state, opts)
  opts = opts or { include_hidden = false }
  local list = opts.include_hidden and current_state.__components or current_state.components
  local current = get_current_element()
  for index, item in ipairs(list) do
    local element = item:as_element()
    if element and element.id == current then return index, element end
  end
end

-- Keep the native tab order in sync with jumps, :tabnext and :mksession.
-- Moving a tab to the front of the remaining suffix leaves the placed prefix
-- intact. nvim_win_call restores focus without triggering TabEnter handlers.
local function apply_order(elements)
  if config:is_tabline() then
    local tabs = api.nvim_list_tabpages()
    if #elements ~= #tabs then return ui.refresh() end
    for _, tab in ipairs(elements) do
      if not api.nvim_tabpage_is_valid(tab.id) then return ui.refresh() end
    end
    for index, tab in ipairs(elements) do
      if api.nvim_tabpage_get_number(tab.id) ~= index then
        api.nvim_win_call(api.nvim_tabpage_get_win(tab.id), function() vim.cmd.tabmove(index - 1) end)
      end
    end
    state.manual_tab_order = true
  else
    state.custom_sort = utils.get_ids(elements)
    if config.options.persist_buffer_sort then utils.save_positions(state.custom_sort) end
  end
  state.components = elements
  ui.refresh()
end

--- Swap two one-based positions. Negative destinations count from the right.
---@param to_index integer
---@param from_index? integer
function M.move_to(to_index, from_index)
  local from = from_index or M.get_current_element_index(state)
  local list = state.components
  local to = to_index < 0 and #list + 1 + to_index or to_index
  if not from or not list[from] or not list[to] or from == to then return end
  local reordered = vim.list_slice(list)
  reordered[from], reordered[to] = list[to], list[from]
  apply_order(reordered)
end

--- Move within the current group. Wrapping also works when every entry is pinned.
---@param direction integer
function M.move(direction)
  if direction == 0 then return end
  local index, element = M.get_current_element_index(state)
  if not index then return end
  local items = state.components
  local target = index + direction
  if not items[target] or items[target].group ~= element.group then
    if not config.options.move_wraps_at_ends then return end
    target = index
    while items[target - direction] and items[target - direction].group == element.group do
      target = target - direction
    end
  end
  M.move_to(target, index)
end

---@param direction integer
function M.cycle(direction)
  if direction == 0 then return end
  -- A hidden tabline may have no recent render. Let Neovim handle navigation
  -- once in that case, even when a previous frame still exists.
  if vim.o.showtabline == 0 then
    if config:is_tabline() then return vim.cmd(direction > 0 and "tabnext" or "tabprevious") end
    return vim.cmd(direction > 0 and "bnext" or "bprevious")
  end
  local index = M.get_current_element_index(state)
  if not index then return end
  local items = state.components
  open_element(items[(index - 1 + direction) % #items + 1].id)
end

function M.get_elements()
  return {
    mode = config.options.mode,
    elements = vim.tbl_map(
      function(elem) return { id = elem.id, name = elem.name, path = elem.path } end,
      state.components
    ),
  }
end

---@alias Direction 'left' | 'right'
-- A close callback may switch tabs, unlist another buffer or call setup().
-- Recheck each target before invoking the next action. A buffer number must
-- never become a tab handle halfway through the loop.
local function close_matching(direction)
  local index = M.get_current_element_index(state)
  if not index then return end
  local options = config.options
  local tabs = config:is_tabline()
  for i, item in ipairs(vim.list_slice(state.components)) do
    if config.options ~= options then break end
    local wanted = (not direction and i ~= index)
      or (direction == "left" and i < index)
      or (direction == "right" and i > index)
    if wanted then
      if tabs and api.nvim_tabpage_is_valid(item.id) then
        handle_close(item.id)
      elseif not tabs and api.nvim_buf_is_valid(item.id) and vim.bo[item.id].buflisted then
        handle_close(item.id)
      end
    end
  end
  ui.refresh()
end

---@param direction Direction
function M.close_in_direction(direction) close_matching(direction) end

function M.close_others() close_matching() end

--- sorts all elements
--- @param sort_by (string|function)?
function M.sort_by(sort_by)
  if next(state.components) == nil then return utils.notify("Unable to find elements to sort, sorry", "warn") end
  local elements = vim.list_slice(state.components)
  sorters.sort(elements, { sort_by = sort_by })
  apply_order(elements)
end

function M.rename_tab(args)
  if #args == 0 then return end
  local tabnr = tonumber(args[1])
  local name = table.concat(args, " ", 2)
  if not tabnr then
    name = table.concat(args, " ")
    tabnr = 0
  end
  tabpage.rename_tab(tabnr, name)
end

_G.___bufferline_private.handle_close = handle_close
_G.___bufferline_private.handle_click = handle_click
_G.___bufferline_private.handle_group_click = handle_group_click

return M
