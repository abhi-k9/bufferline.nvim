-- Clip the already sorted, measured entries to a screen-cell budget. Group
-- markers take space even though navigation and picking skip them.
local M = {}

---@param items bufferline.Component[]
---@param active? bufferline.Component
---@return bufferline.Section, bufferline.Section, bufferline.Section
function M.sections(items, active)
  local before = { length = 0, items = {} }
  local current = { length = 0, items = {} }
  local after = { length = 0, items = {} }
  local side = before
  for _, item in ipairs(items) do
    if not item.hidden then
      if item == active then
        current.items[1], current.length = item, item.length
        side = after
      else
        side.items[#side.items + 1] = item
        side.length = side.length + item.length
      end
    end
  end
  return before, current, after
end

local function marker_width(count, size)
  -- The count consists of ASCII digits, each occupying exactly one cell.
  return count > 0 and #tostring(count) + size or 0
end

-- Advance the edges instead of removing the first array entry on every
-- iteration. Each clipped item is visited once, even on a very narrow screen.
---@param before bufferline.Section
---@param current bufferline.Section
---@param after bufferline.Section
---@param width integer
---@param marker {left_count: integer, right_count: integer, left_element_size: integer, right_element_size: integer}
---@param prepare? fun(item: bufferline.Component) Attach the renderer only to surviving entries.
---@return bufferline.Segment[][], table, bufferline.Component[]
function M.clip(before, current, after, width, marker, prepare)
  if width < current.length then return {}, marker, {} end
  local first, last = 1, #after.items
  local left, right = before.length, after.length
  while true do
    local markers = marker_width(marker.left_count, marker.left_element_size)
      + marker_width(marker.right_count, marker.right_element_size)
    if left + current.length + right + markers <= width then break end
    if first <= #before.items and (left >= right or last == 0) then
      left = left - before.items[first].length
      if before.items[first].focusable ~= false then marker.left_count = marker.left_count + 1 end
      first = first + 1
    elseif last > 0 then
      right = right - after.items[last].length
      if after.items[last].focusable ~= false then marker.right_count = marker.right_count + 1 end
      last = last - 1
    end
    -- Preserve the active label when even the truncation counts won't fit.
    if current.length + markers > width then
      marker.left_count, marker.right_count = 0, 0
    end
  end

  local visible, segments = {}, {}
  vim.list_extend(visible, before.items, first, #before.items)
  vim.list_extend(visible, current.items)
  if last > 0 then vim.list_extend(visible, after.items, 1, last) end
  for index, item in ipairs(visible) do
    if prepare then prepare(item) end
    segments[index] = item.component(visible[index + 1])
  end
  return segments, marker, visible
end

return M
