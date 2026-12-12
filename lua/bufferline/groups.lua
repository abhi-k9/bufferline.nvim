local lazy = require("bufferline.lazy")
local ui = lazy.require("bufferline.ui") ---@module "bufferline.ui"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local models = lazy.require("bufferline.models") ---@module "bufferline.models"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local commands = lazy.require("bufferline.commands") ---@module "bufferline.commands"
local state = lazy.require("bufferline.state") ---@module "bufferline.state"
local C = lazy.require("bufferline.constants") ---@module "bufferline.constants"

----------------------------------------------------------------------------------------------------
-- CONSTANTS
----------------------------------------------------------------------------------------------------

local pins = require("bufferline.pins")
local PINNED_ID = pins.id
local PINNED_NAME = "pinned"
local UNGROUPED_NAME = "ungrouped"
local UNGROUPED_ID = "ungrouped"
local fmt = string.format

local api = vim.api
local M = {}

----------------------------------------------------------------------------------------------------
-- UTILS
----------------------------------------------------------------------------------------------------

--- Remove illegal characters from a group name name
---@param name string
local function format_name(name) return name:gsub("[^%w]+", "_") end

----------------------------------------------------------------------------------------------------
-- SEPARATORS
----------------------------------------------------------------------------------------------------
local separator = {}

local function space_end(hl_groups) return { { highlight = hl_groups.fill.hl_group, text = C.padding } } end

---@param group bufferline.Group,
---@param hls  table<string, table<string, string>>
---@param count string
---@return bufferline.Separators
function separator.pill(group, hls, count)
  local bg_hl = hls.fill.hl_group
  local name, display_name = group.name, group.display_name
  local sep_grp, label_grp = hls[fmt("%s_separator", name)], hls[fmt("%s_label", name)]
  local sep_hl = sep_grp and sep_grp.hl_group or hls.group_separator.hl_group
  local label_hl = label_grp and label_grp.hl_group or hls.group_label.hl_group
  local left, right = "█", "█"
  local indicator = {
    { text = C.padding, highlight = bg_hl },
    { text = left, highlight = sep_hl },
    { text = display_name .. count, highlight = label_hl, attr = { escape = true } },
    { text = right, highlight = sep_hl },
    { text = C.padding, highlight = bg_hl },
  }
  return { sep_start = indicator, sep_end = space_end(hls) }
end

---@param group bufferline.Group,
---@param hls  table<string, table<string, string>>
---@param count string
---@return bufferline.Separators
---@type GroupSeparator
function separator.tab(group, hls, count)
  local hl = hls.fill.hl_group
  local indicator_hl = hls.buffer.hl_group
  local indicator = {
    { highlight = hl, text = C.padding },
    { highlight = indicator_hl, text = C.padding .. group.name .. count .. C.padding },
    { highlight = hl, text = C.padding },
  }
  return { sep_start = indicator, sep_end = space_end(hls) }
end

---@type GroupSeparator
function separator.none() return { sep_start = {}, sep_end = {} } end

----------------------------------------------------------------------------------------------------
-- BUILTIN GROUPS
----------------------------------------------------------------------------------------------------
local builtin = {}

--- @type bufferline.Group
local Group = {}

---@param o bufferline.Group
---@param index number?
---@return bufferline.Group
function Group:new(o, index)
  o = o or { priority = index }
  self.__index = self
  local name = format_name(o.name)
  o = vim.tbl_extend("force", o, {
    id = o.id or name,
    hidden = o.hidden == nil and false or o.hidden,
    name = name,
    display_name = o.name,
    priority = o.priority or index,
  })
  return setmetatable(o, self)
end

-- Built-in groups are templates shared across setup calls.
function Group:with(o) return setmetatable(vim.tbl_extend("force", self, o), Group) end

builtin.ungrouped = Group:new({
  id = UNGROUPED_ID,
  name = UNGROUPED_NAME,
  separator = {
    style = separator.none,
  },
})

builtin.pinned = Group:new({
  id = PINNED_ID,
  name = PINNED_NAME,
  icon = "📌",
  priority = 1,
  separator = {
    style = separator.none,
  },
})

----------------------------------------------------------------------------------------------------
-- STATE
----------------------------------------------------------------------------------------------------

--- @type bufferline.GroupState
local group_state = {
  -- A table of buffers mapped to a specific group by a user
  manual_groupings = {},
  user_groups = {},
  ordered = {},
  --- Represents a list of maps of type `{id = buf_id, index = position in list}`
  --- so that rather than storing the components we store their positions
  --- with an easy way to look them up later.
  --- e.g. `[[group 1, {id = 12, index = 1}, {id = 10, index 2}], [group 2, {id = 5, index = 3}]]`
  components_by_group = {},
}

---@param element bufferline.TabElement
---@return string
local function get_manual_group(element) return group_state.manual_groupings[element.id] end

--- Wrapper to abstract interacting directly with manual groups as the access mechanism
-- can vary i.e. buffer id or path and this should be changed in a centralised way.
---@param id number
---@param group_id string?
local function set_manual_group(id, group_id) group_state.manual_groupings[id] = group_id end

--- Matchers receive a small set of buffer fields. Warn on legacy field access
--- and direct callers to query Neovim with the supplied buffer ID.
---@param obj table
---@return table
local function with_deprecation(obj)
  return setmetatable(obj, {
    __index = function(_, k)
      vim.schedule(function()
        -- stylua: ignore
        vim.deprecate(k, "the buffer ID to get any other value option you need", "v4.0.0", "bufferline")
      end)
    end,
  })
end

---Group buffers based on user criteria
---buffers only carry a copy of the group ID which is then used to retrieve the correct group
---@param buffer bufferline.Buffer
---@return string?
function M.set_id(buffer)
  if vim.tbl_isempty(group_state.user_groups) then return end
  local manual_group = get_manual_group(buffer)
  if manual_group then return manual_group end
  for _, group in ipairs(group_state.ordered) do
    if type(group.matcher) == "function" then
      local matched = group.matcher(with_deprecation({
        id = buffer.id,
        name = buffer.name,
        path = buffer.path,
        modified = buffer.modified,
        buftype = buffer.buftype,
      }))
      if matched then return group.id end
    end
  end
  return UNGROUPED_ID
end

---@param id string
---@return bufferline.Group
function M.get_by_id(id) return group_state.user_groups[id] end

local function generate_sublists(size)
  local list = {}
  for i = 1, size do
    list[i] = {}
  end
  return list
end

---Add group styling to the buffer component
---@param ctx bufferline.RenderContext
---@return bufferline.Segment?
function M.component(ctx)
  local element = ctx.tab
  local hls = ctx.current_highlights
  local group = group_state.user_groups[element.group]
  if not group then return end
  local group_hl = hls[group.name]
  local hl = group_hl or hls.buffer
  if not group.icon then return nil end
  local extends = { { id = ui.components.id.name } }
  if group_hl then extends[#extends + 1] = { id = ui.components.id.duplicates } end
  return {
    text = group.icon,
    highlight = hl,
    attr = { extends = extends },
  }
end

function M.restore_pins() pins.restore(group_state.manual_groupings) end

-- Normalize sparse priorities into dense render slots. Ties follow declaration
-- order, which also makes overlapping matchers deterministic.
local function configure_groups(items)
  local by_id, ordered = {}, {}
  local function register(item, priority)
    local group = Group:new(vim.deepcopy(item), priority)
    if by_id[group.id] then return end
    by_id[group.id] = group
    ordered[#ordered + 1] = group
  end
  for index, item in ipairs(items) do
    register(item, index + 1)
  end
  if not by_id[PINNED_ID] then register(builtin.pinned, 1) end
  if not by_id[UNGROUPED_ID] then register(builtin.ungrouped, math.huge) end

  local positions = {}
  for index, group in ipairs(ordered) do
    positions[group.id] = index
  end
  table.sort(ordered, function(a, b)
    if a.priority == b.priority then return positions[a.id] < positions[b.id] end
    return a.priority < b.priority
  end)
  for slot, group in ipairs(ordered) do
    group.priority = slot
  end
  group_state.user_groups, group_state.ordered = by_id, ordered
end

--- Register groups before config.apply derives their highlight names.
---@param conf bufferline.UserConfig
function M.setup(conf)
  configure_groups(vim.tbl_get(conf, "options", "groups", "items") or {})
  group_state.components_by_group = {}
  for id, group in pairs(group_state.manual_groupings) do
    if not group_state.user_groups[group] then set_manual_group(id, nil) end
  end
  pins.setup(group_state)
end

---Execute a command on each buffer of a group
---@param group_name string
---@param callback fun(member: {id: integer, index: integer})
local function command(group_name, callback)
  local group = utils.find(function(list) return list.name == group_name end, group_state.components_by_group)

  if not group then return end

  utils.for_each(callback, group)
end

---@generic T
---@param attr string
---@return fun(arg: T): bufferline.Group
local function group_by(attr)
  return function(value)
    for _, grp in pairs(group_state.user_groups) do
      if grp[attr] == value then return grp end
    end
  end
end

local group_by_name = group_by("name")
local group_by_priority = group_by("priority")

--- Whether a valid buffer is pinned, independently of rendering or tab scope.
---@param bufnr integer Buffer handle; 0 means the current buffer.
---@return boolean
function M.is_pinned(bufnr)
  if type(bufnr) ~= "number" or bufnr < 0 or bufnr % 1 ~= 0 then return false end
  if bufnr == 0 then bufnr = api.nvim_get_current_buf() end
  return api.nvim_buf_is_valid(bufnr) and group_state.manual_groupings[bufnr] == PINNED_ID
end

---@param element bufferline.TabElement
function M._is_pinned(element) return element.type ~= "tab" and get_manual_group(element) == PINNED_ID end

--- Add a buffer to a group manually
---@param group_name string
---@param element bufferline.TabElement?
function M.add_element(group_name, element)
  local group = group_by_name(group_name)
  if group and element and element.type ~= "tab" and api.nvim_buf_is_valid(element.id) then
    set_manual_group(element.id, group.id)
    pins.save(group_state.manual_groupings)
  end
end

---@param group_name string
---@param element bufferline.TabElement
function M.remove_element(group_name, element)
  local group = group_by_name(group_name)
  if group and element.type ~= "tab" then
    local id = get_manual_group(element)
    set_manual_group(element.id, id ~= group.id and id or nil)
    if group.id == PINNED_ID then pins.save(group_state.manual_groupings) end
  end
end

---@param id number
function M.remove_id_from_manual_groupings(id)
  local old = group_state.manual_groupings[id]
  set_manual_group(id, nil)
  if old == PINNED_ID then pins.save(group_state.manual_groupings) end
end

---@param id string
---@param value boolean
function M.set_hidden(id, value)
  assert(id, "You must pass in a group ID to set its state")
  local group = group_state.user_groups[id]
  if group then group.hidden = value end
end

---@param priority number?
---@param name string?
function M.toggle_hidden(priority, name)
  local group = priority and group_by_priority(priority) or group_by_name(name)
  if group then group.hidden = not group.hidden end
end

---Get the names for all bufferline groups
---@param include_empty boolean?
---@return string[]
local function names(include_empty)
  if not group_state.user_groups then return {} end
  local result = {}
  for _, group in pairs(group_state.components_by_group) do
    if include_empty or (group and #group > 0) then table.insert(result, group.name) end
  end
  return result
end

---@param arg_lead string
---@param cmd_line string
---@param cursor_pos number
---@return string[]
---@diagnostic disable-next-line: unused-local
function M.complete(arg_lead, cmd_line, cursor_pos) return names() end

--- Draw the separator start component for a group
---@param group bufferline.Group
---@param hls bufferline.Highlights?
---@param count number
---@return bufferline.Separators
local function create_indicator(group, hls, count)
  hls = hls or {}
  local count_item = group.hidden and fmt("(%s)", count) or ""
  local seps = group.separator.style(group, hls, count_item)
  if seps.sep_start then
    table.insert(seps.sep_start, ui.make_clickable("handle_group_click", group.priority, { attr = { global = true } }))
  end
  return seps
end

---Create the visual indicators bookending buffer groups
---@param group_id string
---@param components bufferline.Component[]
---@return bufferline.Component?
---@return bufferline.Component?
local function get_group_marker(group_id, components)
  local group = group_state.user_groups[group_id]
  if not group then return end
  local GroupView = models.GroupView
  local hl_groups = config.highlights

  group.separator = group.separator or {}
  --- NOTE: the default buffer group style is the pill
  group.separator.style = group.separator.style or separator.pill
  if not group.separator.style then return end

  local seps = create_indicator(group, hl_groups, #components)
  local s_start, s_end = seps.sep_start, seps.sep_end
  local group_start, group_end
  local s_start_length = ui.get_component_size(s_start)
  local s_end_length = ui.get_component_size(s_end)
  if s_start_length > 0 then
    group_start = GroupView:new({
      type = "group_start",
      length = s_start_length,
      component = function() return s_start end,
    })
  end
  if s_end_length > 0 then
    group_end = GroupView:new({
      type = "group_end",
      length = s_end_length,
      component = function() return s_end end,
    })
  end
  return group_start, group_end
end

--- Bucket members by group priority. Each membership stores the buffer ID for
--- commands and its input index so render() can recover the original component.
---@param components bufferline.Component[]
---@return bufferline.Component[], bufferline.ComponentsByGroup
local function sort_by_groups(components)
  local sorted = {}
  local clustered = generate_sublists(vim.tbl_count(group_state.user_groups))
  for index, tab in ipairs(components) do
    local buf = tab:as_element()
    if buf then
      local group = group_state.user_groups[buf.group]
      local sublist = clustered[group.priority]
      if not sublist.name then
        sublist.id = group.id
        sublist.name = group.name
        sublist.priority = group.priority
        sublist.hidden = group.hidden
        sublist.display_name = group.display_name
      end
      table.insert(sublist, { id = buf.id, index = index })
      table.insert(sorted, buf)
    end
  end
  return sorted, clustered
end

function M.get_all() return group_state.user_groups end

---@alias group_actions "close" | "toggle"
---Execute an action on a group of buffers
---@param name string
---@param action group_actions | fun(member: {id: integer, index: integer})
function M.action(name, action)
  assert(name, "A name must be passed to execute a group action")
  if config:is_tabline() then return end
  if action == "close" then
    -- A scope switch, filter or pin change can precede the next redraw. Resolve
    -- members now, including collapsed entries, before any close mutates them.
    local group = group_by_name(name)
    if not group then return end
    local targets = require("bufferline.buffers").get_components(state)
    for _, buffer in ipairs(targets) do
      if group_state.user_groups[group.id] ~= group then break end
      if buffer.group == group.id and api.nvim_buf_is_valid(buffer.id) and vim.bo[buffer.id].buflisted then
        commands.unpin_and_close(buffer.id)
      end
    end
    ui.refresh()
  elseif action == "toggle" then
    M.toggle_hidden(nil, name)
    ui.refresh()
  elseif type(action) == "function" then
    command(name, action)
  end
end

function M.toggle_pin()
  if config:is_tabline() then return end
  local _, element = commands.get_current_element_index(state)
  if not element then return end
  if M._is_pinned(element) then
    M.remove_element("pinned", element)
  else
    M.add_element("pinned", element)
  end
  ui.refresh()
end

function M.handle_group_enter()
  if config:is_tabline() then return end
  local options = config.options
  local _, element = commands.get_current_element_index(state, { include_hidden = true })
  if not element or not element.group then return end
  local current_group = M.get_by_id(element.group)
  if options.groups.options.toggle_hidden_on_enter then
    if current_group.hidden then M.set_hidden(current_group.id, false) end
  end
  utils.for_each(function(tab)
    local group = M.get_by_id(tab.group)
    if group and group.auto_close and group.id ~= current_group.id then M.set_hidden(group.id, true) end
  end, state.components)
end

--- Flatten groups in priority order. Each sorter sees only one group's members,
--- so reordering files preserves the boundary between pinned and unpinned files.
---@param components bufferline.Component[]
---@param sorter fun(list: bufferline.Component[]):bufferline.Component[]
---@return bufferline.Component[]
function M.render(components, sorter)
  components, group_state.components_by_group = sort_by_groups(components)
  if vim.tbl_isempty(group_state.components_by_group) then return components end
  local result = {} ---@type bufferline.Component[]
  for _, sublist in ipairs(group_state.components_by_group) do
    local buf_group_id = sublist.id
    local buf_group = group_state.user_groups[buf_group_id]
    local items = utils.map(function(map)
      local t = components[map.index]
      -- Retain collapsed members for the picker. State and layout read this flag.
      t.hidden = buf_group and buf_group.hidden
      return t
    end, sublist)
    items = sorter(items)

    if #sublist > 0 then
      local group_start, group_end = get_group_marker(buf_group_id, sublist)
      if group_start then
        table.insert(items, 1, group_start)
        items[#items + 1] = group_end
      end
    end
    vim.list_extend(result, items)
  end
  return result
end

M.builtin = builtin
M.separator = separator

if utils.is_test() then
  M.state = group_state
  M.sort_by_groups = sort_by_groups
  M.get_manual_group = get_manual_group
  M.set_manual_group = set_manual_group
end

return M
