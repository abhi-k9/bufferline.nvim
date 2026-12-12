local M = {}

local lazy = require("bufferline.lazy")
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"

-----------------------------------------------------------------------------//
-- State
-----------------------------------------------------------------------------//

---@type bufferline.State
local state = {
  is_picking = false,
  hovered = nil,
  custom_sort = nil,
  current_element_index = nil,
  components = {},
  __components = {},
  visible_components = {},
  left_offset_size = 0,
  right_offset_size = 0,
}

-- Manual buffer order is session state and survives switching display modes.
function M.reset_render()
  state.components, state.__components, state.visible_components = {}, {}, {}
  state.current_element_index, state.hovered = nil, nil
  state.left_offset_size, state.right_offset_size = 0, 0
  state.manual_tab_order, state.is_picking = false, false
end

---@param list bufferline.Component[]
---@return bufferline.Component[]
local function filter_invisible(list)
  return utils.fold(function(accum, item)
    if item.focusable ~= false and not item.hidden then table.insert(accum, item) end
    return accum
  end, list, {})
end

-- Both navigation lists omit collapsed entries and group markers. The picker
-- reads __components so it can still offer a buffer inside a collapsed group.
local component_keys = { "components", "visible_components" }

---@param new_state bufferline.State
function M.set(new_state)
  for key, value in pairs(new_state) do
    -- An omitted key means "keep". Callers pass vim.NIL to clear a field.
    if value == vim.NIL then value = nil end
    if vim.tbl_contains(component_keys, key) then
      value = filter_invisible(value --[=[@as bufferline.Component[]]=])
    end
    state[key] = value
  end
end

return setmetatable(M, {
  __index = state,
  __newindex = state,
})
