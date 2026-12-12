-- Group labels participate in width clipping, but never in numeric jumps.
-- The registry supplies a group and member count. Drawing leaves both intact.
local lazy = require("bufferline.lazy")
local ui = lazy.require("bufferline.ui")
local models = lazy.require("bufferline.models")
local C = require("bufferline.constants")
local fmt = string.format
local M = {}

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
    {
      highlight = indicator_hl,
      text = C.padding .. group.display_name .. count .. C.padding,
      attr = { escape = true },
    },
    { highlight = hl, text = C.padding },
  }
  return { sep_start = indicator, sep_end = space_end(hls) }
end

---@type GroupSeparator
function separator.none() return { sep_start = {}, sep_end = {} } end

local function marker(kind, parts)
  if not parts then return end
  local length = ui.get_component_size(parts)
  if length == 0 then return end
  return models.GroupView:new({
    type = kind,
    length = length,
    component = function() return parts end,
  })
end

---@param group bufferline.Group
---@param count integer
---@param highlights bufferline.Highlights
---@return bufferline.Component?, bufferline.Component?
function M.markers(group, count, highlights)
  local style = group.separator and group.separator.style or separator.pill
  if style == separator.none then return end
  local label = group.hidden and fmt("(%s)", count) or ""
  local parts = style(group, highlights, label)
  local start = parts.sep_start
  if start and #start > 0 then
    -- A custom style may reuse its segment list across frames. Add the
    -- clickable wrapper to a copy so handlers cannot accumulate on redraw.
    start = vim.list_slice(start)
    start[#start + 1] = ui.make_clickable("handle_group_click", group.priority, { attr = { global = true } })
  end
  return marker("group_start", start), marker("group_end", parts.sep_end)
end

M.separator = separator
return M
