local M = {}

local api = vim.api
local fmt = string.format
local lazy = require("bufferline.lazy")
local groups = lazy.require("bufferline.groups") ---@module "bufferline.groups"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local highlights = lazy.require("bufferline.highlights") ---@module "bufferline.highlights"
local colors = lazy.require("bufferline.colors") ---@module "bufferline.colors"
local constants = lazy.require("bufferline.constants") ---@module "bufferline.constants"

---@enum bufferline.StylePreset
local PRESETS = {
  default = 1,
  minimal = 2,
  no_bold = 3,
  no_italic = 4,
}

---The local class instance of the merged user's configuration
---this includes all default values and highlights filled out
---@type bufferline.Config
local config = {}

---The class definition for the user configuration
---@type bufferline.Config
local Config = {}

function Config:new(o)
  assert(o, "User options must be passed in")
  self.__index = self
  -- Merging defaults mutates the working copy. A caller can reuse the same
  -- options table across setups, including when switching display modes.
  local original = o
  o = vim.deepcopy(original)
  o.user = vim.deepcopy(original)
  setmetatable(o, self)
  return o
end

---Combine user preferences with defaults preferring the user's own settings
---@param defaults bufferline.Config
---@return bufferline.Config
function Config:merge(defaults)
  assert(defaults and type(defaults) == "table", "A valid config table must be passed to merge")
  self.options = vim.tbl_deep_extend("force", defaults.options, self.options or {})
  self.highlights = vim.tbl_deep_extend("force", defaults.highlights, self.highlights or {})
  return self
end

local deprecations = {
  show_buffer_default_icon = {
    name = "show_buffer_default_icon",
    alternative = "get_element_icon = function(buf) return require('nvim-web-devicons').get_icon(..., {default = false})",
    version = "4.0.0",
  },
}

---@param options bufferline.Options
local function validate_user_options(options)
  if not options then return end
  for key, _ in pairs(options) do
    local item = deprecations[key]
    if item then vim.schedule(function() vim.deprecate(item.name, item.alternative, item.version, "bufferline") end) end
  end
  if options.diagnostics == "nvim_lsp" and options.diagnostics_update_in_insert then
    vim.schedule(
      function()
        vim.deprecate(
          "diagnostics_update_in_insert",
          "vim.diagnostic.config { update_in_insert = true }",
          "4.6.3",
          "bufferline"
        )
      end
    )
  end
end

local function validate_user_highlights(defaults, hls)
  -- Only top-level overrides name built-in groups. Sidebar and group
  -- settings are nested in options and never reach this table.
  local unknown = {}
  for key in pairs(hls or {}) do
    if not defaults.highlights[key] then unknown[#unknown + 1] = key end
  end
  if #unknown > 0 then
    table.sort(unknown)
    utils.notify("Unknown highlights (" .. table.concat(unknown, ", ") .. "). See :help bufferline-highlights", "error")
  end
end

--- Check that the user has not placed setting in the wrong tables
---@param conf bufferline.UserConfig
local function validate_config_structure(conf)
  local invalid = {}
  for key, _ in pairs(conf) do
    if key ~= "options" and key ~= "highlights" then table.insert(invalid, " - " .. key) end
  end
  if next(invalid) then
    utils.notify({
      "All configuration should be inside of the options or highlights table",
      "the following keys are in the wrong place",
      unpack(invalid),
    }, "warn")
  end
end

---Ensure the user has only specified highlight groups that exist
---@param defaults bufferline.Config
---@param resolved bufferline.Highlights
function Config:validate(defaults, resolved)
  validate_config_structure(self.user)
  validate_user_options(self.user.options)
  validate_user_highlights(defaults, resolved)
end

function Config:mode()
  if not self.options then return "buffers" end
  return self.options.mode
end

function Config:is_bufferline() return self:mode() == "buffers" end

function Config:is_tabline() return self:mode() == "tabs" end

---Derive the colors for the bufferline
---@param preset bufferline.StylePreset | bufferline.StylePreset[]
---@return bufferline.Highlights
local function derive_colors(preset)
  local hex = colors.get_color
  local tint = colors.shade_color
  if type(preset) ~= "table" then preset = { preset } end
  local is_minimal = vim.tbl_contains(preset, PRESETS.minimal)
  local italic = not vim.tbl_contains(preset, PRESETS.no_italic)
  local bold = not vim.tbl_contains(preset, PRESETS.no_bold)

  local comment_fg = hex({
    name = "Comment",
    attribute = "fg",
    fallback = { name = "Normal", attribute = "fg" },
  })

  local normal_fg = hex({ name = "Normal", attribute = "fg" })
  local normal_bg = hex({ name = "Normal", attribute = "bg" })
  local string_fg = hex({ name = "String", attribute = "fg" })

  -- Themes may define only the underline color for a severity.
  local function severity_color(name, fallback)
    return hex({
      name = name,
      attribute = "fg",
      fallback = { name = name, attribute = "sp", fallback = { name = fallback, attribute = "fg" } },
    })
  end
  local severity_colors = {
    error = severity_color("DiagnosticError", "Error"),
    warning = severity_color("DiagnosticWarn", "WarningMsg"),
    info = severity_color("DiagnosticInfo", "Normal"),
    hint = severity_color("DiagnosticHint", "Directory"),
  }

  local tabline_sel_bg = hex({
    name = "TabLineSel",
    attribute = "bg",
    not_match = normal_bg,
    fallback = {
      name = "TabLineSel",
      attribute = "fg",
      not_match = normal_bg,
      fallback = { name = "WildMenu", attribute = "fg" },
    },
  })

  local win_separator_fg = hex({
    name = "WinSeparator",
    attribute = "fg",
    fallback = {
      name = "VertSplit",
      attribute = "fg",
    },
  })

  -- If the colorscheme is bright we shouldn't do as much shading
  -- as this makes light color schemes harder to read
  local is_bright_background = colors.color_is_bright(normal_bg)
  local separator_shading = is_bright_background and -20 or -45
  local background_shading = is_bright_background and -12 or -25
  local diagnostic_shading = is_bright_background and -12 or -25

  local duplicate_color = tint(comment_fg, -5)
  local visible_bg = is_minimal and normal_bg or tint(normal_bg, -8)
  local visible_fg = is_minimal and tint(normal_fg, -30) or comment_fg
  local separator_background_color = is_minimal and normal_bg or tint(normal_bg, separator_shading)
  local background_color = is_minimal and normal_bg or tint(normal_bg, background_shading)

  -- diagnostic colors by default are a few shades darker
  local normal_diagnostic_fg = tint(normal_fg, diagnostic_shading)
  local comment_diagnostic_fg = tint(comment_fg, diagnostic_shading)
  local indicator_style = vim.tbl_get(config, "user", "options", "indicator", "style")
  local has_underline_indicator = indicator_style == "underline"

  local underline_sp = has_underline_indicator and tabline_sel_bg or nil

  local trunc_marker_fg = comment_fg
  local trunc_marker_bg = separator_background_color

  local palette = {
    trunc_marker = {
      fg = trunc_marker_fg,
      bg = trunc_marker_bg,
    },
    fill = {
      fg = comment_fg,
      bg = separator_background_color,
    },
    group_separator = {
      fg = comment_fg,
      bg = separator_background_color,
    },
    group_label = {
      bg = comment_fg,
      fg = separator_background_color,
    },
    tab = {
      fg = comment_fg,
      bg = background_color,
    },
    tab_selected = {
      fg = tabline_sel_bg,
      bg = normal_bg,
      sp = underline_sp,
      bold = is_minimal and bold,
      underline = has_underline_indicator,
    },
    tab_close = {
      fg = comment_fg,
      bg = background_color,
    },
    close_button = {
      fg = comment_fg,
      bg = background_color,
    },
    close_button_visible = {
      fg = visible_fg,
      bg = visible_bg,
    },
    close_button_selected = {
      fg = normal_fg,
      bg = normal_bg,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    background = {
      fg = comment_fg,
      bg = background_color,
    },
    buffer = {
      fg = comment_fg,
      bg = background_color,
    },
    buffer_visible = {
      fg = visible_fg,
      bg = visible_bg,
      italic = is_minimal and italic,
      bold = is_minimal and bold,
    },
    buffer_selected = {
      fg = normal_fg,
      bg = normal_bg,
      bold = bold,
      italic = italic,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    numbers = {
      fg = comment_fg,
      bg = background_color,
    },
    numbers_selected = {
      fg = normal_fg,
      bg = normal_bg,
      bold = bold,
      italic = italic,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    numbers_visible = {
      fg = visible_fg,
      bg = visible_bg,
    },
    diagnostic = {
      fg = comment_diagnostic_fg,
      bg = background_color,
    },
    diagnostic_visible = {
      fg = comment_diagnostic_fg,
      bg = visible_bg,
    },
    diagnostic_selected = {
      fg = normal_diagnostic_fg,
      bg = normal_bg,
      bold = bold,
      italic = italic,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    modified = {
      fg = string_fg,
      bg = background_color,
    },
    modified_visible = {
      fg = string_fg,
      bg = visible_bg,
    },
    modified_selected = {
      fg = string_fg,
      bg = normal_bg,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    duplicate_selected = {
      fg = duplicate_color,
      italic = italic,
      bg = normal_bg,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    duplicate_visible = {
      fg = duplicate_color,
      italic = italic,
      bg = visible_bg,
    },
    duplicate = {
      fg = duplicate_color,
      italic = italic,
      bg = background_color,
    },
    separator_selected = {
      fg = separator_background_color,
      bg = normal_bg,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    separator_visible = {
      fg = separator_background_color,
      bg = visible_bg,
    },
    separator = {
      fg = separator_background_color,
      bg = background_color,
    },
    tab_separator = {
      fg = separator_background_color,
      bg = background_color,
    },
    tab_separator_selected = {
      fg = separator_background_color,
      bg = normal_bg,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    indicator_selected = {
      fg = tabline_sel_bg,
      bg = normal_bg,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    indicator_visible = {
      fg = visible_bg,
      bg = visible_bg,
    },
    pick_selected = {
      fg = severity_colors.error,
      bg = normal_bg,
      bold = bold,
      italic = italic,
      sp = underline_sp,
      underline = has_underline_indicator,
    },
    pick_visible = {
      fg = severity_colors.error,
      bg = visible_bg,
      bold = bold,
      italic = italic,
    },
    pick = {
      fg = severity_colors.error,
      bg = background_color,
      bold = bold,
      italic = italic,
    },
    offset_separator = {
      fg = win_separator_fg,
      bg = separator_background_color,
    },
  }
  -- Build distinct tables for each key. A user override for one severity
  -- or visibility must never change the others during the config merge.
  local function selected(fg)
    return {
      fg = fg,
      bg = normal_bg,
      bold = bold,
      italic = italic,
      underline = has_underline_indicator,
      sp = underline_sp or fg,
    }
  end
  for name, fg in pairs(severity_colors) do
    local badge = tint(fg, diagnostic_shading)
    palette[name] = { fg = comment_fg, bg = background_color, sp = fg }
    palette[name .. "_visible"] = {
      fg = visible_fg,
      bg = visible_bg,
      italic = is_minimal and italic,
      bold = is_minimal and bold,
    }
    palette[name .. "_selected"] = selected(fg)
    palette[name .. "_diagnostic"] = { fg = comment_diagnostic_fg, bg = background_color, sp = badge }
    palette[name .. "_diagnostic_visible"] = { fg = comment_diagnostic_fg, bg = visible_bg }
    palette[name .. "_diagnostic_selected"] = selected(badge)
  end
  return palette
end

---@return bufferline.Config
local function get_defaults()
  local preset = vim.tbl_get(config, "user", "options", "style_preset") --[[@as bufferline.StylePreset]]
  ---@type bufferline.Options
  local opts = {
    mode = "buffers",
    themable = true, -- whether or not bufferline highlights can be overridden externally
    style_preset = preset,
    numbers = "none",
    buffer_close_icon = "",
    modified_icon = "●",
    close_icon = "",
    close_command = "bdelete %d",
    left_mouse_command = "buffer %d",
    middle_mouse_command = nil,
    indicator = { icon = constants.indicator, style = "icon" },
    clickable_trunc_markers = false,
    left_trunc_marker = "",
    right_trunc_marker = "",
    separator_style = "thin",
    name_formatter = nil,
    truncate_names = true,
    tab_size = 18,
    max_name_length = 18,
    color_icons = true,
    show_buffer_icons = true,
    show_buffer_close_icons = true,
    get_element_icon = nil,
    show_close_icon = true,
    show_tab_indicators = true,
    show_duplicate_prefix = true,
    duplicates_across_groups = true,
    enforce_regular_tabs = false,
    compact = false,
    always_show_bufferline = true,
    auto_toggle_bufferline = true,
    persist_buffer_sort = true,
    move_wraps_at_ends = false,
    max_prefix_length = 15,
    sort_by = "id",
    diagnostics = false,
    diagnostics_cache = false,
    diagnostics_indicator = nil,
    diagnostics_highlight_name = true,
    diagnostics_update_in_insert = true,
    diagnostics_update_on_event = true,
    offsets = {},
    groups = { items = {}, options = { toggle_hidden_on_enter = true } },
    hover = { enabled = false, reveal = {}, delay = 200 },
    debug = { logging = false },
    pick = {
      alphabet = "abcdefghijklmopqrstuvwxyzABCDEFGHIJKLMOPQRSTUVWXYZ1234567890",
    },
  }
  return { options = opts, highlights = derive_colors(opts.style_preset) }
end

--- Convert highlights specified as tables to the correct existing colours
---@param map bufferline.Highlights
local function resolve_user_highlight_links(map)
  if not map or vim.tbl_isempty(map) then return {} end
  -- we deep copy the highlights table as assigning the attributes
  -- will only pass the references so will mutate the original table otherwise
  local updated = vim.deepcopy(map)
  for hl, attributes in pairs(map) do
    for attribute, value in pairs(attributes) do
      if type(value) == "table" then
        if value.highlight and value.attribute then
          updated[hl][attribute] = colors.get_color({
            name = value.highlight,
            attribute = value.attribute,
            cterm = attribute:match("cterm") ~= nil,
          })
        else
          updated[hl][attribute] = nil
          utils.notify(fmt("removing %s as it is not formatted correctly", hl), "warn")
        end
      end
    end
  end
  return updated
end

--- Resolve (and update) any incompatible options based on the values of other options
--- e.g. in tabline only certain values are valid/certain options no longer make sense.
function Config:resolve(defaults)
  local user, hl = self.user.highlights, self.highlights
  if type(user) == "function" then hl = user(defaults) end
  self.highlights = resolve_user_highlight_links(hl)

  local indicator_icon = vim.tbl_get(self, "options", "indicator_icon")
  if indicator_icon then self.options.indicator = { icon = indicator_icon, style = "icon" } end

  if self:is_tabline() then
    local opts = defaults.options
    opts.sort_by = "tabs"
    if opts.show_tab_indicators then opts.show_tab_indicators = false end
    opts.close_command = utils.close_tab
    opts.left_mouse_command = api.nvim_set_current_tabpage
  end
  -- An explicit right-click mapping (including false) always wins.
  if self.options and self.options.close_command ~= nil then
    defaults.options.right_mouse_command = self.options.close_command
  else
    defaults.options.right_mouse_command = defaults.options.close_command
  end
  return hl
end

---Generate highlight groups from user
---@param map {[string]: {fg: string, bg: string}}
local function set_highlight_names(map)
  for name, opts in pairs(map) do
    opts.hl_group = highlights.generate_name(name)
  end
end

---Add highlight groups for a group
---@param hls bufferline.Highlights
local function set_group_highlights(hls)
  for _, group in pairs(groups.get_all()) do
    local group_hl, name = group.highlight, group.name
    if group_hl and type(group_hl) == "table" then
      local sep_name = fmt("%s_separator", name)
      local label_name = fmt("%s_label", name)
      local selected_name = fmt("%s_selected", name)
      local visible_name = fmt("%s_visible", name)
      hls[sep_name] = {
        fg = group_hl.fg or group_hl.sp or hls.group_separator.fg,
        bg = hls.fill.bg,
      }
      hls[label_name] = {
        fg = hls.fill.bg,
        bg = group_hl.fg or group_hl.sp or hls.group_separator.fg,
      }

      hls[name] = vim.tbl_extend("keep", group_hl, hls.buffer)
      hls[visible_name] = vim.tbl_extend("keep", group_hl, hls.buffer_visible)
      hls[selected_name] = vim.tbl_extend("keep", group_hl, hls.buffer_selected)
    end
  end
end

--- Resolve mode-specific defaults before merging user overrides. Groups must
--- already be registered so their highlights can be derived from that palette.
--- @param quiet boolean? Pass true to skip validation when reapplying a colorscheme.
--- @return bufferline.Config
function M.apply(quiet)
  local defaults = get_defaults()
  local resolved = config:resolve(defaults)
  if not quiet then config:validate(defaults, resolved) end
  config:merge(defaults)
  set_group_highlights(config.highlights)
  set_highlight_names(config.highlights)
  return config
end

--- Keep the original user options so a colorscheme change can derive fresh
--- defaults and reapply the same overrides.
---@param c bufferline.UserConfig?
function M.setup(c) config = Config:new(c or {}) end

---Update highlight colours when the colour scheme changes by resetting the user config
---to what was initially passed in and reload the highlighting
function M.update_highlights()
  M.setup(config.user)
  M.apply(true)
  return config
end

---Get the user's configuration or a key from it
---@return bufferline.Config?
function M.get()
  if config then return config end
end

if _G.__TEST then
  function M.__reset() config = nil end
end

M.STYLE_PRESETS = PRESETS

return setmetatable(M, {
  __index = function(_, k) return config[k] end,
})
