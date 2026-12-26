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

---Get the current element i.e. tab or buffer
---@return number
local function get_current_element()
  if config:is_tabline() then return api.nvim_get_current_tabpage() end
  return api.nvim_get_current_buf()
end

local function valid_target(id)
  if type(id) ~= "number" or id <= 0 then return false end
  if config:is_tabline() then return api.nvim_tabpage_is_valid(id) end
  return api.nvim_buf_is_valid(id) and vim.bo[id].buflisted
end

-- A failed handler is never an invitation to run a fallback deletion.
-- Ex actions run after mouse dispatch, when the scope may already have changed.
local function handle_user_command(command, id, closing)
  if not command or command == "" or not valid_target(id) then return end
  local options, tab = config.options, api.nvim_get_current_tabpage()
  local function invoke()
    if options ~= config.options or not valid_target(id) then return end
    local buffers = config:is_bufferline()
    if buffers and tab ~= api.nvim_get_current_tabpage() then return end
    local ok, err = pcall(function()
      if type(command) == "function" then
        command(id)
      else
        vim.cmd(fmt(command, id))
      end
    end)
    if not ok then
      utils.notify("Action failed for " .. id .. ": " .. tostring(err), "warn")
      return false
    end
    -- :bdelete can leave a valid, unloaded buffer. A refusal, scope
    -- change or disabled action must leave its membership intact.
    if
      closing
      and buffers
      and api.nvim_buf_is_valid(id)
      and not api.nvim_buf_is_loaded(id)
      and not vim.bo[id].buflisted
    then
      groups.remove_id_from_manual_groupings(id)
    end
    return true
  end
  if type(command) == "function" then return invoke() end
  vim.schedule(function()
    if invoke() then ui.refresh() end
  end)
end

--- Open a stored buffer number or tabpage handle. Its position on screen may
--- have changed since the caller selected it.
---@param id number
local function open_element(id)
  if config:is_tabline() then
    if api.nvim_tabpage_is_valid(id) then api.nvim_set_current_tabpage(id) end
  elseif api.nvim_buf_is_valid(id) and vim.bo[id].buflisted then
    local open = config.options.open_buffer
    if open then return handle_user_command(open, id) end
    api.nvim_set_current_buf(id)
  end
end

---@param position number
local function handle_group_click(position)
  groups.toggle_hidden(position)
  ui.refresh()
end

---@param id number
function M.close(id) return handle_user_command(config.options.close_command, id, true) end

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
  local action = options[cmds[button]]
  if action == options.close_command then return M.close(id) end
  handle_user_command(action, id)
end

---Call func with the entry at a one-based viewport position and the visible list.
---@param index number
---@param func fun(element: bufferline.Component, visible: bufferline.Component[])
function M.exec(index, func)
  local target = state.visible_components[index]
  if target and type(func) == "function" then func(target, state.visible_components) end
end

function M.pick() pick.choose_then(open_element) end

local pending_selection

function M.select(components)
  local tab_mode = config:is_tabline()
  local origin, options = api.nvim_get_current_tabpage(), config.options
  local request = {}
  pending_selection = request
  local position = 0
  local items, counts = {}, {}
  -- Include clipped and collapsed entries. as_element() skips group markers.
  for _, component in ipairs(components) do
    local element = component:as_element()
    if element then
      if not element.hidden then
        position = position + 1
        element.jump_position = position
      end
      items[#items + 1] = element
      counts[element.name] = (counts[element.name] or 0) + 1
    end
  end
  if #items == 0 then return end
  vim.ui.select(items, {
    prompt = tab_mode and "Select tabpage" or "Select buffer",
    kind = tab_mode and "bufferline_tabpage" or "bufferline_buffer",
    format_item = function(item)
      local label = (item.jump_position and item.jump_position .. "  " or "") .. item.name
      if counts[item.name] > 1 then
        if tab_mode and api.nvim_tabpage_is_valid(item.id) then
          label = label .. " [tab " .. api.nvim_tabpage_get_number(item.id) .. "]"
        end
        local directory = item.path ~= "" and vim.fn.fnamemodify(item.path, ":~:.:h")
        if directory then label = label .. " — " .. directory end
        if not tab_mode then label = "[#" .. item.id .. "] " .. label end
      end
      if not tab_mode and groups.is_pinned(item.id) then label = label .. " [pinned]" end
      if item.modified then label = label .. " [modified]" end
      return label
    end,
  }, function(item)
    -- Providers can invoke a callback late, twice, or after another picker.
    if pending_selection ~= request then return end
    pending_selection = nil
    if not item or config.options ~= options or origin ~= api.nvim_get_current_tabpage() then return end
    if not vim.tbl_contains(items, item) or not valid_target(item.id) then return end
    if not tab_mode and not require("bufferline.buffers").accepts(item.id) then return end
    if not tab_mode and item.hidden and options.groups.options.toggle_hidden_on_enter then
      groups.set_hidden(item.group, false)
    end
    open_element(item.id)
  end)
end

function M.close_with_pick() pick.choose_then(M.close) end

function M.unpin_and_close(id) return M.close(id or get_current_element()) end

-- Reuse the focusable order until membership, grouping or the active tab
-- changes. User filters can change without any notification from Neovim.
local function jump_order()
  if config:is_tabline() then return state.components end
  if state.rendered_tab == api.nvim_get_current_tabpage() and not config.options.custom_filter then
    return state.components
  end
  local tab, options = api.nvim_get_current_tabpage(), config.options
  local components = require("bufferline.buffers").collect()
  -- A filter or formatter may itself switch tabs or replace setup().
  if tab ~= api.nvim_get_current_tabpage() or options ~= config.options then return {} end
  return state.focusable(components)
end

---Jump by viewport position, or by full jump order when absolute is true.
---A missing position (including -1) selects the last entry in that list.
---@param num number|string
---@param absolute boolean?
function M.go_to(num, absolute)
  num = type(num) == "string" and tonumber(num) or num
  local list = absolute and jump_order() or state.visible_components
  local element = list[num]
  if num == -1 or not element then element = list[#list] end

  if element then open_element(element.id) end
end

---@param list bufferline.Component[]
---@return number?
---@return bufferline.TabElement?
function M.get_current_element_index(list)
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
    require("bufferline.order").set(elements)
    state.rendered_tab = api.nvim_get_current_tabpage()
  end
  state.components = elements
  ui.refresh()
end

local function swap(list, to_index, from)
  local to = to_index < 0 and #list + 1 + to_index or to_index
  if not from or not list[from] or not list[to] or from == to then return end
  local reordered = vim.list_slice(list)
  reordered[from], reordered[to] = list[to], list[from]
  apply_order(reordered)
  if list[from].group ~= list[to].group then state.rendered_tab = nil end
end

--- Swap two one-based positions. Negative destinations count from the right.
---@param to_index integer
---@param from_index? integer
function M.move_to(to_index, from_index)
  local list = jump_order()
  swap(list, to_index, from_index or M.get_current_element_index(list))
end

--- Move within the current group. Wrapping also works when every entry is pinned.
---@param direction integer
function M.move(direction)
  if direction == 0 then return end
  local items = jump_order()
  local index, element = M.get_current_element_index(items)
  if not index then return end
  local target = index + direction
  if not items[target] or items[target].group ~= element.group then
    if not config.options.move_wraps_at_ends then return end
    target = index
    while items[target - direction] and items[target - direction].group == element.group do
      target = target - direction
    end
  end
  swap(items, target, index)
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
  local items = jump_order()
  local current = get_current_element()
  local _, index = utils.find(function(item) return item.id == current end, items)
  if not index then return end
  open_element(items[(index - 1 + direction) % #items + 1].id)
end

function M.get_elements(components)
  local elements = {}
  for _, item in ipairs(components or state.components) do
    if item.focusable ~= false and not item.hidden then
      elements[#elements + 1] = { id = item.id, name = item.name, path = item.path }
    end
  end
  return { mode = config.options.mode, elements = elements }
end

---@alias Direction 'left' | 'right'
-- A close callback may switch tabs, unlist another buffer or call setup().
-- Recheck each target before invoking the next action. A buffer number must
-- never become a tab handle halfway through the loop.
local function close_matching(direction)
  -- The current tab's listed buffers, filter and order can all change
  -- before the next tabline evaluation. Never close from a stale frame.
  local elements = require("bufferline").get_elements({ refresh = true }).elements
  local current = get_current_element()
  local _, index = utils.find(function(item) return item.id == current end, elements)
  if not index then return end
  local options = config.options
  local tab = api.nvim_get_current_tabpage()
  for i, item in ipairs(elements) do
    if config.options ~= options then break end
    local wanted = (not direction and i ~= index)
      or (direction == "left" and i < index)
      or (direction == "right" and i > index)
    if config:is_bufferline() and tab ~= api.nvim_get_current_tabpage() then break end
    if wanted and M.close(item.id) == false then break end
  end
  ui.refresh()
end

---@param direction Direction
function M.close_in_direction(direction) close_matching(direction) end

function M.close_others() close_matching() end

--- sorts all elements
--- @param sort_by (string|function)?
function M.sort_by(sort_by)
  local elements = vim.list_slice(jump_order())
  if next(elements) == nil then return utils.notify("Unable to find elements to sort, sorry", "warn") end
  sorters.sort(elements, { sort_by = sort_by })
  apply_order(elements)
  -- A sort may mix groups. Regroup before a following move or jump.
  if config:is_bufferline() then state.rendered_tab = nil end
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

_G.___bufferline_private.handle_close = M.close
_G.___bufferline_private.handle_click = handle_click
_G.___bufferline_private.handle_group_click = handle_group_click
_G.___bufferline_private.handle_truncation = function(_, _, button)
  if button ~= "l" then return end
  local options, tab = config.options, api.nvim_get_current_tabpage()
  vim.schedule(function()
    if options == config.options and tab == api.nvim_get_current_tabpage() then require("bufferline").select() end
  end)
end

return M
