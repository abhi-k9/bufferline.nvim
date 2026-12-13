-----------------------------------------------------------------------------//
-- UI
-----------------------------------------------------------------------------//
local lazy = require("bufferline.lazy")
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local constants = lazy.require("bufferline.constants") ---@module "bufferline.constants"
local highlights = lazy.require("bufferline.highlights") ---@module "bufferline.highlights"
local pick = lazy.require("bufferline.pick") ---@module "bufferline.pick"
local groups = lazy.require("bufferline.groups") ---@module "bufferline.groups"
local diagnostics = lazy.require("bufferline.diagnostics") ---@module "bufferline.diagnostics"
local duplicates = lazy.require("bufferline.duplicates") ---@module "bufferline.duplicates"
local numbers = lazy.require("bufferline.numbers") ---@module "bufferline.numbers"
local custom_area = lazy.require("bufferline.custom_area") ---@module "bufferline.custom_area"
local offset = lazy.require("bufferline.offset") ---@module "bufferline.offset"
local state = lazy.require("bufferline.state") ---@module "bufferline.state"

local layout = require("bufferline.layout")
local segment = require("bufferline.segments")
local get_component_size, set_id, has_text = segment.width, segment.set_id, segment.has_text

local M = {}

local api = vim.api

local sep_names = constants.sep_names
local sep_chars = constants.sep_chars
-- string.len counts number of bytes and so the unicode icons are counted
-- larger than their display width. So we use nvim's strwidth
local strwidth = vim.api.nvim_strwidth
local padding = constants.padding
local visibility = constants.visibility

local components = {
  id = {
    diagnostics = "diagnostics",
    name = "name",
    icon = "icon",
    number = "number",
    groups = "groups",
    duplicates = "duplicates",
    close = "close",
    modified = "modified",
    pick = "pick",
  },
}

----------------------------------------------------------------------------------------------------
-- Hover events
----------------------------------------------------------------------------------------------------

---@param item bufferline.Component?
local function set_hover_state(item)
  if item == vim.NIL then
    if not state.hovered then return end
  elseif state.hovered and state.hovered.id == item.id then
    return
  end
  state.set({ hovered = item })
  M.refresh()
end

---@class HoverOpts
---@field cursor_pos integer

---@param _ integer
---@param opts HoverOpts
function M.on_hover_over(_, opts)
  local mouse_pos, pos = opts.cursor_pos, state.left_offset_size
  -- screencol is one-based. Group markers occupy cells without becoming
  -- hover targets, and the blank fill area must clear any prior hover.
  for _, item in ipairs(state.visible_items) do
    local next_pos = pos + item.length
    if mouse_pos > pos and mouse_pos <= next_pos then
      if item.focusable ~= false then return set_hover_state(item) end
      break
    end
    pos = next_pos
  end
  if state.hovered then set_hover_state(vim.NIL) end
end

function M.on_hover_out() set_hover_state(vim.NIL) end

---Collect optional segments in display order, including after nil entries.
local function assemble(...)
  local result = {}
  for i = 1, select("#", ...) do
    result[#result + 1] = select(i, ...)
  end
  return result
end

-- A batch of diagnostic or hover events needs one scheduled redraw. Clear the
-- flag before drawing so events raised during that redraw can request another.
local redraw_pending = false

function M.refresh()
  if redraw_pending then return end
  redraw_pending = true
  vim.schedule(function()
    redraw_pending = false
    vim.cmd.redrawtabline()
  end)
end

---Add click action to a component
---@param func_name string
---@param id number
---@param component bufferline.Segment
function M.make_clickable(func_name, id, component)
  component.attr = component.attr or {}
  component.attr.prefix = "%" .. id .. "@v:lua.___bufferline_private." .. func_name .. "@"
  -- the %X works as a closing label. @see :h tabline
  component.attr.suffix = "%X"
  return component
end

---@param options bufferline.Options
---@param hls bufferline.Highlights
---@param tab_count integer
---@return bufferline.Segment[]
local function get_tab_close_button(options, hls, tab_count)
  if options.show_close_icon and tab_count > 1 then
    local button = { text = padding .. options.close_icon .. padding, highlight = hls.tab_close.hl_group }
    if options.mode == "tabs" then
      M.make_clickable("handle_close", api.nvim_get_current_tabpage(), button)
    else
      -- In buffer mode this is a native tabpage control, not a buffer action.
      button.attr = { prefix = "%999X" }
    end
    return { button }
  end
  return {}
end

---@param ctx bufferline.RenderContext
---@param length number
---@return integer,integer
local function padding_sizes(ctx, length)
  local options = ctx.options
  local size = math.max(0, math.floor((options.tab_size - length) / 2))
  if options.show_buffer_close_icons then return size, size end
  local icon = ctx.width(options.buffer_close_icon)
  return size + icon, math.max(0, size - icon)
end

--- @param buffer bufferline.TabElement
--- @param hl_defs bufferline.Highlights
--- @param vis bufferline.Visibility
--- @return bufferline.Segment?
local function get_icon(buffer, hl_defs, vis)
  local icon = buffer.icon
  local original_hl = buffer.icon_highlight

  if not icon or icon == "" then return end
  if not original_hl or original_hl == "" then return { text = icon } end

  local icon_hl = highlights.set_icon_highlight(vis, hl_defs, original_hl)
  return { text = icon, highlight = icon_hl, attr = { text = "%*" } }
end

---Determine if the separator style is one of the slant options
---@param style string
---@return boolean
local function is_slant(style)
  return style == sep_names.slant
    or style == sep_names.padded_slant
    or style == sep_names.slope
    or style == sep_names.padded_slope
end

--- "▍" "░"
--- Reference: https://en.wikipedia.org/wiki/Block_Elements
--- @param focused boolean
--- @param style table | string
local function get_separator(focused, style)
  if type(style) == "table" then return focused and style[1] or style[2] end
  ---@diagnostic disable-next-line: undefined-field
  local chars = sep_chars[style] or sep_chars.thin
  if is_slant(style) then return chars[1], chars[2] end
  return focused and chars[1] or chars[2]
end

--- @return bufferline.Segment?
local function get_close_icon(context)
  local options = context.options
  if not options.show_buffer_close_icons then return end
  if
    options.hover.enabled
    and context.visibility ~= visibility.SELECTED
    and vim.tbl_contains(options.hover.reveal, "close")
  then
    if not state.hovered or state.hovered.id ~= context.tab.id then return end
  end
  local buffer_close_icon = options.buffer_close_icon
  local close_button_hl = context.current_highlights.close_button
  return { text = buffer_close_icon, highlight = close_button_hl }
end

--- @param context bufferline.RenderContext
--- @return bufferline.Segment?
local function add_indicator(context)
  local element = context.tab
  local hl = context.highlights or config.highlights
  local curr_hl = context.current_highlights
  local options = context.options or config.options
  local style = options.separator_style
  local symbol, highlight = padding, nil

  if is_slant(style) then return { text = symbol, highlight = highlight } end

  local vis = context.visibility or element:visibility()
  local is_current = vis == visibility.SELECTED

  symbol = is_current and options.indicator.icon or symbol
  highlight = is_current and hl.indicator_selected.hl_group
    or vis == visibility.INACTIVE and hl.indicator_visible.hl_group
    or curr_hl.buffer

  if options.indicator.style ~= "icon" then return { text = padding, highlight = highlight } end

  -- since all non-current buffers do not have an indicator they need
  -- to be padded to make up the difference in size
  return { text = symbol, highlight = highlight }
end

--- The suffix can be either the modified icon, space to replace the icon if
--- a user has turned them off or the close icon if the element is not currently modified
--- @param context bufferline.RenderContext
--- @return bufferline.Segment, boolean?
local function add_suffix(context)
  local element = context.tab
  local hl = context.current_highlights
  if not element.modified then
    local close = get_close_icon(context)
    if close then return close, true end
  end
  -- Reserve the modified glyph's cells when a hidden close button leaves
  -- the suffix empty, so an edit doesn't shift the other labels.
  local symbol = context.options.modified_icon
  return {
    text = element.modified and symbol or string.rep(padding, context.width(symbol)),
    highlight = element.modified and hl.modified or nil,
  }
end

--- Reserve both separators while measuring. A non-slanted final entry
--- drops its trailing separator once the visible neighbors are known.
--- @param context bufferline.RenderContext
--- @return bufferline.Segment?, bufferline.Segment
local function add_separators(context)
  local hl = context.highlights
  local options = context.options
  local style = options.separator_style
  local focused = context.visibility ~= visibility.NONE
  local right_sep, left_sep = get_separator(focused, style)
  local sep_hl = is_slant(style) and context.current_highlights.separator or hl.separator.hl_group

  local left_separator = left_sep and { text = left_sep, highlight = sep_hl } or nil
  local right_separator = { text = right_sep, highlight = sep_hl }
  return left_separator, right_separator
end

-- if we are enforcing regular tab size then all components will try and fit
-- into the maximum tab size. If not we enforce a minimum tab size
-- and allow components to be larger than the max.
---@param context bufferline.RenderContext
---@return number
local function get_max_length(context)
  local options = context.options or config.options
  if options.enforce_regular_tabs then
    return options.tab_size - strwidth(options.modified_icon) - strwidth(context.tab.icon) - 2
  end
  return options.truncate_names and options.max_name_length or math.huge
end

---@param ctx bufferline.RenderContext
---@return bufferline.Segment
local function get_name(ctx)
  local name = ctx.name or utils.truncate_name(ctx.tab.name, get_max_length(ctx))
  return { text = name, highlight = ctx.current_highlights.buffer, attr = { escape = true } }
end

---@param id number
---@return bufferline.Segment
local function tab_click_handler(id) return M.make_clickable("handle_click", id, { attr = { global = true } }) end

---@class SpacingOpts
---@field when any
---@field highlight string

---Create a spacing component that can be dependent on other items in a component
---@param opts SpacingOpts?
---@return bufferline.Segment?
local function spacing(opts)
  opts = opts or { when = true }
  if not opts.when then return end
  return { text = constants.padding, highlight = opts.highlight }
end

local function compact_element(ctx, number, diagnostic, name, width)
  -- While picking, a clipped key would make the entry unreachable. Otherwise
  -- give the filename priority and fit details into the remaining cells.
  local element = ctx.tab
  local hl = ctx.current_highlights
  local key_width = ctx.is_picking and element.letter and strwidth(element.letter) + 1 or 0
  local label = utils.truncate_name(name, math.max(1, width - key_width))
  if strwidth(label) > width then label = "." end
  local remaining = width - strwidth(label)
  local segments = { tab_click_handler(element.id) }
  local function append(text, highlight)
    if #segments > 1 then segments[#segments + 1] = spacing({ when = true, highlight = hl.buffer }) end
    segments[#segments + 1] = { text = text, highlight = highlight, attr = { escape = true } }
  end
  local function add_detail(text, highlight)
    if not text or text == "" then return end
    local size = strwidth(text) + 1
    if size > remaining then return end
    append(text, highlight)
    remaining = remaining - size
  end

  if ctx.is_picking then add_detail(element.letter, hl.pick) end
  if number then add_detail(tostring(number.text), number.highlight) end
  append(label, hl.buffer)
  if element.modified then add_detail(ctx.options.modified_icon, hl.modified) end
  if has_text(diagnostic) then
    local summary = element.diagnostics
    local severity = summary.level
    local count = summary.errors[severity] or summary.count
    local suffix = count < summary.count and "+" or ""
    add_detail(severity:sub(1, 1):upper() .. count .. suffix, diagnostic.highlight)
  end
  return segments
end

---@param trunc_icon string
---@param count_hl string
---@param icon_hl string
---@param count number
---@return bufferline.Segment[]?
local function get_trunc_marker(trunc_icon, count_hl, icon_hl, count)
  if count > 0 then
    local marker = {
      { highlight = count_hl, text = padding .. count .. padding },
      { highlight = icon_hl, text = trunc_icon .. padding },
    }
    if config.options.clickable_trunc_markers then
      marker[#marker + 1] = M.make_clickable("handle_truncation", 0, { attr = { global = true } })
    end
    return marker
  end
end

---@param tab_indicators table<string, bufferline.Segment>
---@param options bufferline.Options
---@return bufferline.Segment[]
---@return integer
local function get_tab_indicator(tab_indicators, options)
  local items, length = {}, 0
  if not options.show_tab_indicators or #tab_indicators <= 1 then return items, length end
  for _, tab in ipairs(tab_indicators) do
    local component = tab.component
    table.insert(items, component)
    length = length + get_component_size(component)
  end
  return items, length
end

---@return bufferline.Frame
function M.new_frame()
  local tabs = config:is_tabline()
  -- Repeated glyphs (including wide separators) share a measurement for
  -- this redraw only. ambiwidth and setcellwidths() can change between frames.
  local widths = { [""] = 0, [" "] = 1 }
  local function width(text)
    if text == nil then return 0 end
    if type(text) == "table" then text = table.concat(text) end
    if widths[text] then return widths[text] end
    local cells = strwidth(text)
    widths[text] = cells
    return cells
  end
  local visible = {}
  if not tabs then
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      visible[api.nvim_win_get_buf(win)] = true
    end
  end
  return {
    current = tabs and api.nvim_get_current_tabpage() or api.nvim_get_current_buf(),
    visible = visible,
    measured = {},
    decorations = {},
    width = width,
    options = config.options,
    highlights = config.highlights,
    cache = {},
  }
end

-- Only the active/visible decoration and separator style affect their
-- widths. Group colors still resolve separately when segments are emitted.
local function decoration_width(frame, ctx)
  local vis = ctx.visibility
  if frame.decorations[vis] then return frame.decorations[vis] end
  local left, right = add_separators(ctx)
  local length = frame.width(add_indicator(ctx).text) + frame.width(right.text)
  if left then length = length + frame.width(left.text) end
  frame.decorations[vis] = length
  return length
end

-- The closure kept on a visible entry captures only its own measurements.
-- In particular it cannot keep the other (clipped) entries' contexts alive.
---@param ctx bufferline.Measurement
local function prepare(ctx)
  local element, hl = ctx.tab, ctx.current_highlights
  local left, right = add_separators(ctx)
  local diagnostic = ctx.label and diagnostics.component(ctx, ctx.label) or nil
  local name = get_name(ctx)
  element.component = function(next_item)
    local icon = ctx.key
    if not icon and ctx.options.show_buffer_icons then icon = get_icon(element, ctx.highlights, ctx.visibility) end
    local suffix = ctx.suffix
    if ctx.clickable then M.make_clickable("handle_close", element.id, suffix) end
    local trailing = left or (next_item and not next_item:is_end())
    return assemble(
      left,
      tab_click_handler(element.id),
      add_indicator(ctx),
      { text = padding:rep(ctx.left_pad), highlight = hl.buffer },
      set_id(ctx.number, components.id.number),
      spacing({ when = ctx.number }),
      set_id(icon, components.id.icon),
      spacing({ when = icon }),
      set_id(ctx.group, components.id.groups),
      spacing({ when = ctx.group }),
      set_id(ctx.prefix, components.id.duplicates),
      set_id(name, components.id.name),
      spacing({ when = true, highlight = hl.buffer }),
      set_id(diagnostic, components.id.diagnostics),
      spacing({ when = has_text(diagnostic) }),
      { text = padding:rep(ctx.right_pad), highlight = hl.buffer },
      suffix,
      spacing(),
      trailing and right or nil
    )
  end
end

--- @param current_state bufferline.State
--- @param element bufferline.TabElement
--- @param frame? bufferline.Frame
--- @return bufferline.TabElement
function M.element(current_state, element, frame)
  local standalone = not frame
  frame = frame or M.new_frame()
  local vis = element:visibility(frame)
  local width = frame.width
  ---@type bufferline.Measurement
  local ctx = {
    width = width,
    tab = element,
    visibility = vis,
    options = frame.options,
    highlights = frame.highlights,
    current_highlights = highlights.for_element(element, vis, frame),
    is_picking = current_state.is_picking,
  }

  -- Formatters can change widths and may have side effects. Evaluate them
  -- once in jump order, even for entries later clipped from the viewport.
  ctx.prefix = duplicates.component(ctx)
  ctx.group = element.group and groups.component(ctx) or nil
  ctx.label = diagnostics.label(ctx)
  ctx.key = ctx.is_picking and element.letter and pick.component(ctx) or nil
  local icon_text = ctx.key and ctx.key.text or (ctx.options.show_buffer_icons and element.icon or "")
  ctx.number = numbers.component(ctx)
  ctx.suffix, ctx.clickable = add_suffix(ctx)
  ctx.name = utils.truncate_name(element.name, get_max_length(ctx), width)

  local name_size = width(ctx.name) + width(icon_text) + width(ctx.suffix.text) + 1
  if ctx.prefix then name_size = name_size + width(ctx.prefix.text) end
  ctx.left_pad, ctx.right_pad = padding_sizes(ctx, name_size)
  local length = name_size + ctx.left_pad + ctx.right_pad + decoration_width(frame, ctx) + 1
  if icon_text ~= "" then length = length + 1 end
  if ctx.number then length = length + width(tostring(ctx.number.text)) + 1 end
  if ctx.group then length = length + width(ctx.group.text) + 1 end
  if ctx.label and ctx.label ~= "" then length = length + width(ctx.label) + 1 end
  element.length = length

  -- The width function owns the frame's string table. A visible click
  -- target shouldn't retain measurements of every off-screen filename.
  ctx.width = strwidth
  if standalone then
    prepare(ctx)
  else
    frame.measured[element] = ctx
  end
  if ctx.options.compact and vis == visibility.SELECTED then
    element.render_compact = function(name, budget)
      local diagnostic = ctx.label and diagnostics.component(ctx, ctx.label) or nil
      return compact_element(ctx, ctx.number, diagnostic, name, budget)
    end
  end
  return element
end

---@class BufferlineTablineData
---@field str string
---@field left_offset_size integer
---@field right_offset_size integer
---@field segments bufferline.Segment[][]
---@field visible_components bufferline.TabElement[]

--- @param items bufferline.Component[]
--- @param tab_indicators table[]
--- @param tab_count integer
--- @param active? bufferline.TabElement
--- @param frame? bufferline.Frame
--- @return BufferlineTablineData
function M.tabline(items, tab_indicators, tab_count, active, frame)
  local function prepare_visible(item)
    -- Group markers already supply their own component function.
    local measured = frame and frame.measured[item]
    if measured then prepare(measured) end
  end
  local options = config.options
  local hl = config.highlights
  local right_align = { { highlight = hl.fill.hl_group, text = "%=" } }

  local tab_close_button = get_tab_close_button(options, hl, tab_count)
  local tab_close_button_length = get_component_size(tab_close_button)

  local tab_indicator_segments, tab_indicator_length = get_tab_indicator(tab_indicators, options)

  -- NOTE: this estimates the size of the truncation marker as we don't know how big it will be yet
  local left_trunc_icon = options.left_trunc_marker
  local right_trunc_icon = options.right_trunc_marker
  local left_element_size = strwidth(left_trunc_icon) + 3
  local right_element_size = strwidth(right_trunc_icon) + 3

  local offsets = offset.get()
  local custom_area_size, left_area, right_area, left_width, right_width = custom_area.get()

  local available_width = vim.o.columns
    - custom_area_size
    - offsets.total_size
    - tab_indicator_length
    - tab_close_button_length

  local before, current, after = layout.sections(items, active)
  local segments, marker, visible_components
  if active and active.render_compact and current.length > available_width then
    local name = active.name == "" and "[No Name]" or vim.fn.strtrans(active.name)
    local width = vim.o.columns - custom_area_size - offsets.total_size
    if width < math.min(strwidth(name), vim.o.columns) then
      offsets = { left = "", right = "", left_size = 0, right_size = 0 }
      left_area, right_area, left_width, right_width = "", "", 0, 0
      width = vim.o.columns
    end
    prepare_visible(active)
    local compact = active.render_compact(name, width)
    active.length = get_component_size(compact)
    segments, marker, visible_components = { compact }, { left_count = 0, right_count = 0 }, { active }
    tab_indicator_segments, tab_close_button = {}, {}
  else
    segments, marker, visible_components = layout.clip(before, current, after, available_width, {
      left_count = 0,
      right_count = 0,
      left_element_size = left_element_size,
      right_element_size = right_element_size,
    }, prepare_visible)
  end

  if options.hover.enabled then
    -- Use the actual separator widths after clipping for mouse hit testing.
    for index, item in ipairs(visible_components) do
      item.length = get_component_size(segments[index])
    end
  end

  local marker_hl = hl.trunc_marker.hl_group
  local left_marker = get_trunc_marker(left_trunc_icon, marker_hl, marker_hl, marker.left_count)
  local right_marker = get_trunc_marker(right_trunc_icon, marker_hl, marker_hl, marker.right_count)

  -- Custom areas already contain formatted tabline text. Append each part in
  -- display order, then allocate the final string once.
  local out = { offsets.left, left_area }
  segment.append(out, left_marker)
  for _, parts in ipairs(segments) do
    segment.append(out, parts)
  end
  segment.append(out, right_marker)
  segment.append(out, right_align)
  for _, parts in ipairs(tab_indicator_segments) do
    segment.append(out, parts)
  end
  segment.append(out, tab_close_button)
  out[#out + 1] = right_area
  out[#out + 1] = offsets.right
  local tabline = table.concat(out)

  local left_offset_size = offsets.left_size + left_width
  local left_marker_size = left_marker and get_component_size(left_marker) or 0
  local right_offset_size = offsets.right_size + right_width
  local right_marker_size = right_marker and get_component_size(right_marker) or 0

  return {
    str = tabline,
    segments = segments,
    visible_components = visible_components,
    right_offset_size = right_offset_size + right_marker_size,
    left_offset_size = left_offset_size + left_marker_size,
  }
end

M.get_component_size = get_component_size
M.components = components

if utils.is_test() then
  M.to_tabline_str = function(parts)
    local out = {}
    segment.append(out, parts)
    return table.concat(out)
  end
  M.set_id = set_id
  M.add_indicator = add_indicator
  M.get_name = get_name
end

return M
