local M = {}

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
  visible_items = {},
  left_offset_size = 0,
  right_offset_size = 0,
}

-- Manual buffer order is session state and survives switching display modes.
function M.reset_render()
  state.components, state.__components, state.visible_components = {}, {}, {}
  state.rendered_tab = nil
  state.visible_items = {}
  state.current_element_index, state.hovered = nil, nil
  state.left_offset_size, state.right_offset_size = 0, 0
  state.manual_tab_order, state.is_picking = false, false
end

---@param list bufferline.Component[]
---@return bufferline.Component[]
local function filter_invisible(list)
  local visible = {}
  for _, item in ipairs(list) do
    if item.focusable ~= false and not item.hidden then visible[#visible + 1] = item end
  end
  return visible
end

-- Both navigation lists omit collapsed entries and group markers. The picker
-- reads __components so it can still offer a buffer inside a collapsed group.
local component_keys = { components = true, visible_components = true }

---@param new_state bufferline.State
function M.set(new_state)
  for key, value in pairs(new_state) do
    -- An omitted key means "keep". Callers pass vim.NIL to clear a field.
    if value == vim.NIL then value = nil end
    -- Hit testing counts group markers, but position-based jumps skip them.
    if key == "visible_components" then state.visible_items = value end
    if component_keys[key] then
      value = filter_invisible(value --[=[@as bufferline.Component[]]=])
    end
    state[key] = value
  end

  -- A hover event may be the last mouse movement for many redraws. Match
  -- its ID against the new viewport so it cannot retain an obsolete frame.
  if new_state.visible_components and state.hovered then
    local id = state.hovered.id
    state.hovered = nil
    for _, item in ipairs(state.visible_components) do
      if item.id == id then
        state.hovered = item
        break
      end
    end
  end
end

return setmetatable(M, {
  __index = state,
  __newindex = state,
})
