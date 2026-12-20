local lazy = require("bufferline.lazy")
local ui = lazy.require("bufferline.ui") ---@module "bufferline.ui"
local pick = lazy.require("bufferline.pick") ---@module "bufferline.pick"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local constants = lazy.require("bufferline.constants") ---@module "bufferline.constants"
local duplicates = lazy.require("bufferline.duplicates") ---@module "bufferline.duplicates"
local diagnostics = lazy.require("bufferline.diagnostics") ---@module "bufferline.diagnostics"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local models = lazy.require("bufferline.models") ---@module "bufferline.models"

local api = vim.api

local M = {}

local padding = constants.padding

local function tab_click_component(num) return "%" .. num .. "T" end

-- A tab-local name can belong to another plugin. Read only the label,
-- never copy the entire tab variable dictionary (which can include sessions).
local function render(tab, number, active, left, right, h)
  local hl = active and h.tab_selected.hl_group or h.tab.hl_group
  local sep = active and h.tab_separator_selected.hl_group or h.tab_separator.hl_group
  local name = vim.t[tab].name
  if type(name) ~= "string" and type(name) ~= "number" then name = number end
  return {
    { highlight = sep, text = left },
    {
      highlight = hl,
      text = padding .. name .. padding,
      attr = { prefix = tab_click_component(number), escape = true },
    },
    { highlight = sep, text = right },
  }
end

-- The command takes a tab number in the current tab order. Tab-local variables
-- and the API calls below use the stable handle for that tab.
function M.rename_tab(tabnr, name)
  local tab = tabnr == 0 and api.nvim_get_current_tabpage() or api.nvim_list_tabpages()[tabnr]
  if not tab then return utils.notify("No tabpage numbered " .. tabnr, "warn") end
  if name == "" then name = tostring(api.nvim_tabpage_get_number(tab)) end
  api.nvim_tabpage_set_var(tab, "name", name)
  ui.refresh()
end

function M.get()
  local current = api.nvim_get_current_tabpage()
  local h, style = config.highlights, config.options.separator_style
  local chars = type(style) == "table" and style or constants.sep_chars[style] or constants.sep_chars.thin
  local left, right = chars[1], chars[2]
  if style ~= "thick" and style ~= "thin" then
    left, right = right, left
  end
  return utils.map(
    function(tab, number)
      return {
        component = render(tab, number, current == tab, left, right, h),
        id = number,
        windows = api.nvim_tabpage_list_wins(tab),
      }
    end,
    api.nvim_list_tabpages()
  )
end

local function get_active_buf_for_tab(tab_num)
  local window = api.nvim_tabpage_get_win(tab_num)
  return api.nvim_win_get_buf(window)
end

---Choose the active window's buffer as the buffer for that tab
---@param buf integer
---@return string
local function get_buffer_name(buf)
  local name = (buf and api.nvim_buf_is_valid(buf)) and api.nvim_buf_get_name(buf)
  if not name or name == "" then name = "[No Name]" end
  return name
end

local function get_valid_tabs()
  return vim.tbl_filter(function(t) return api.nvim_tabpage_is_valid(t) end, api.nvim_list_tabpages())
end

--- Get tab buffers based on open windows within the tab
--- this is similar to tabpagebuflist but doesn't involve
--- the viml round trip or the quirk where it occasionally returns
--- a number
---@param tab_num number
---@return number[]
local function get_tab_buffers(tab_num) return vim.tbl_map(api.nvim_win_get_buf, api.nvim_tabpage_list_wins(tab_num)) end

local function get_diagnostics(buffers, all_diagnostics)
  -- Two splits can show the same buffer. Count its diagnostics once per tab.
  local seen, summaries = {}, {}
  for _, buffer in ipairs(buffers) do
    local item = all_diagnostics[buffer]
    if not seen[buffer] and item and item.count > 0 then
      seen[buffer] = true
      summaries[#summaries + 1] = item
    end
  end
  return diagnostics.combine(summaries)
end

---@param state bufferline.State
---@return bufferline.Tab[]
function M.get_components(state)
  local options = config.options
  local tabs = get_valid_tabs()

  local Tabpage = models.Tabpage
  ---@type bufferline.Tab[]
  local components = {}
  pick.reset()
  duplicates.reset()

  local filter = options.custom_filter
  local all_diagnostics = diagnostics.get(options)

  for i, tab_num in ipairs(tabs) do
    local active_buf = get_active_buf_for_tab(tab_num)
    local buffers = get_tab_buffers(tab_num)
    local buffer = active_buf
    if filter then
      local filtered = require("bufferline.buffers").filter(buffers, filter)
      -- Keep the tab and its window list when every buffer is rejected.
      if #filtered > 0 then buffers = filtered end
      if not vim.tbl_contains(filtered, active_buf) then buffer = buffers[1] end
    end
    local path = get_buffer_name(buffer)
    local name = vim.t[tab_num].name
    local tab = Tabpage:new({
      name = type(name) == "string" and name or nil,
      path = path,
      buf = buffer,
      buffers = buffers,
      id = tab_num,
      ordinal = i,
      number_ordinal = i,
      diagnostics = get_diagnostics(buffers, all_diagnostics),
      name_formatter = options.name_formatter,
      hidden = false,
      focusable = true,
    })
    tab.letter = pick.get(tab)
    components[#components + 1] = tab
  end
  return duplicates.mark(components)
end

return M
