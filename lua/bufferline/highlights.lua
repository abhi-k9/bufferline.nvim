local fmt = string.format
local lazy = require("bufferline.lazy")
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local constants = lazy.require("bufferline.constants") ---@module "bufferline.constants"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local groups = lazy.require("bufferline.groups") ---@module "bufferline.groups"
local colors = require("bufferline.colors") ---@module "bufferline.colors"
local log = lazy.require("bufferline.utils.log") ---@module "bufferline.utils.log"

local api = vim.api
local visibility = constants.visibility
local if_nil = vim.nonnil or vim.F.if_nil
local M = {}

local PREFIX = "BufferLine"

--- Convert a config key such as "buffer_selected" into the Neovim highlight
--- group "BufferLineBufferSelected", which colorschemes can override.
---@param name string
function M.generate_name(name) return PREFIX .. name:gsub("_(.)", name.upper):gsub("^%l", string.upper) end

--- Wrap a string in vim's tabline highlight syntax
---@param item string
---@return string
function M.hl(item)
  if not item then return "" end
  return fmt("%%#%s#", item)
end

local hl_keys = {
  fg = true,
  bg = true,
  sp = true,
  default = true,
  link = true,
  italic = true,
  bold = true,
  underline = true,
  undercurl = true,
  underdot = true,
}

local terminal_keys = { ctermfg = true, ctermbg = true, cterm = true }

local function filter_invalid_keys(hl)
  -- Color mode can change between setup calls or colorschemes.
  local terminal = not vim.o.termguicolors
  local result = {}
  for key, value in pairs(hl) do
    if hl_keys[key] or (terminal and terminal_keys[key]) then result[key] = value end
  end
  return result
end

---Apply a single highlight
---@param name string
---@param opts {[string]: string | boolean}
---@return {[string]: string | boolean}?
function M.set(name, opts)
  if not opts or vim.tbl_isempty(opts) then return end
  local hl = filter_invalid_keys(opts)
  hl.default = if_nil(opts.default, config.options.themable)
  local ok, msg = pcall(api.nvim_set_hl, 0, name, hl)
  if ok then return hl end
  utils.notify(fmt("Failed setting %s highlight, something isn't configured correctly: %s", name, msg), "error")
end

-- A theme can emit ColorScheme without clearing existing highlights.
-- Only replace a default if the live definition is still the one we wrote.
local definitions = {}

local function set_palette(name, attrs)
  if if_nil(attrs.default, config.options.themable) then
    local current = api.nvim_get_hl(0, { name = name, link = true, create = false })
    if not vim.tbl_isempty(current) and not vim.deep_equal(current, definitions[name]) then
      definitions[name] = nil
      return
    end
    attrs = vim.tbl_extend("force", attrs, { default = false })
  end
  if M.set(name, attrs) then definitions[name] = api.nvim_get_hl(0, { name = name, link = true }) end
end

--- @param conf bufferline.Config
function M.set_all(conf)
  local msgs = {}
  for name, opts in pairs(conf.highlights) do
    if not opts or not opts.hl_group then
      msgs[#msgs + 1] = fmt("* %s - %s", name, vim.inspect(opts))
    else
      set_palette(opts.hl_group, opts)
    end
  end
  if next(msgs) then
    utils.notify(fmt("Error setting highlight group(s) for: \n%s", table.concat(msgs, "\n")), "error")
  end
end

local icon_hl_cache, area_hl_cache = {}, {}

function M.reset_caches()
  icon_hl_cache = {}
  -- Retain the last definition to distinguish it from a theme override.
  for _, entry in pairs(area_hl_cache) do
    entry.attrs = nil
  end
end

-- Dynamic text is not a style change. Only replace an existing definition
-- when it still belongs to this custom area, preserving theme overrides.
function M.set_area(name, attrs)
  local previous = area_hl_cache[name]
  if previous and vim.deep_equal(previous.attrs, attrs) then return end
  local current = api.nvim_get_hl(0, { name = name, link = true, create = false })
  local owned = vim.tbl_isempty(current) or (previous and previous.owned and vim.deep_equal(previous.hl, current))
  if owned and not M.set(name, vim.tbl_extend("force", attrs, { default = false })) then return end
  area_hl_cache[name] = {
    attrs = vim.deepcopy(attrs),
    owned = owned,
    hl = owned and api.nvim_get_hl(0, { name = name, link = true }) or nil,
  }
end

--- Generate and set a highlight for an element's icon
--- this value is cached until the colorscheme changes to prevent
--- redundant calls to set the same highlight constantly
---@param state bufferline.Visibility
---@param hls bufferline.Highlights
---@param base_hl string
---@return string
function M.set_icon_highlight(state, hls, base_hl)
  local state_props = ({
    [visibility.INACTIVE] = { "Inactive", hls.buffer_visible },
    [visibility.SELECTED] = { "Selected", hls.buffer_selected },
    [visibility.NONE] = { "", hls.background },
  })[state]
  local icon_hl, parent = PREFIX .. base_hl .. state_props[1], state_props[2]
  if icon_hl_cache[icon_hl] then return icon_hl end

  local color_icons = config.options.color_icons
  local color = not color_icons and "NONE"
  local hl_colors = vim.tbl_extend("force", parent, {
    fg = color or colors.get_color({ name = base_hl, attribute = "fg" }),
    ctermfg = color or colors.get_color({ name = base_hl, attribute = "fg", cterm = true }),
    italic = false,
    bold = false,
    hl_group = icon_hl,
  })
  set_palette(icon_hl, hl_colors)
  icon_hl_cache[icon_hl] = true
  return icon_hl
end

local suffix = { [visibility.INACTIVE] = "_visible", [visibility.SELECTED] = "_selected" }

---@param vis bufferline.Visibility
---@param hls bufferline.Highlights
---@param name string
---@param base string?
---@return string
local function get_hl_group_for_state(vis, hls, name, base)
  if not base then base = name end
  local hl_name = suffix[vis] and name .. suffix[vis] or base
  if hls[hl_name].hl_group then return hls[hl_name].hl_group end
  log.debug(fmt("%s highlight not found", name))
  return ""
end

-- Entries in the same group and visibility state share read-only highlights
-- for one redraw. A new frame sees any changes to groups or colorschemes.
---@param element bufferline.Buffer | bufferline.Tab
---@param vis bufferline.Visibility
---@param frame bufferline.Frame
---@return table<string, string>
function M.for_element(element, vis, frame)
  local key = element.group or false
  local cache = frame.cache[key]
  if not cache then
    cache = {}
    frame.cache[key] = cache
  end
  if cache[vis] then return cache[vis] end
  local hl = {}

  ---@param name string
  ---@param fallback string?
  local function hl_group(name, fallback) return get_hl_group_for_state(vis, frame.highlights, name, fallback) end

  hl.modified = hl_group("modified")
  hl.duplicate = hl_group("duplicate")
  hl.pick = hl_group("pick")
  hl.separator = hl_group("separator")
  hl.diagnostic = hl_group("diagnostic")
  hl.error = hl_group("error")
  hl.error_diagnostic = hl_group("error_diagnostic")
  hl.warning = hl_group("warning")
  hl.warning_diagnostic = hl_group("warning_diagnostic")
  hl.info = hl_group("info")
  hl.info_diagnostic = hl_group("info_diagnostic")
  hl.hint = hl_group("hint")
  hl.hint_diagnostic = hl_group("hint_diagnostic")
  hl.close_button = hl_group("close_button")
  hl.numbers = hl_group("numbers")
  hl.buffer = hl_group("buffer", "background")
  hl.background = hl.buffer

  -- A styled group replaces the label color without changing its background key.
  if element.group then
    local group = groups.get_by_id(element.group)
    if group and group.name and group.highlight then hl.buffer = hl_group(group.name) end
  end
  cache[vis] = hl
  return hl
end

return M
