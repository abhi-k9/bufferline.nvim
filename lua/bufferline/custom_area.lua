local lazy = require("bufferline.lazy")
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local highlights = lazy.require("bufferline.highlights") ---@module "bufferline.highlights"

local M = {}

local api = vim.api
local fmt = string.format

---generate a custom highlight group
---@param index integer
---@param side string
---@param section {fg: string, bg: string, text: string, link: string}
---@param bg string?
local function create_hl(index, side, section, bg)
  if section.link then return highlights.hl(section.link) end
  local name = fmt("BufferLine%sCustomAreaText%d", side:gsub("^%l", string.upper), index)
  -- Callbacks may reuse this table across colorscheme changes.
  local attrs = vim.tbl_extend("force", section, { bg = section.bg or bg })
  attrs.text = nil
  highlights.set_area(name, attrs)
  return highlights.hl(name)
end

---@param text string
---@return number
local function get_size(text)
  -- A custom area may contain tabline expressions. Budget its evaluated width.
  ---@type table<string, number>
  local data = api.nvim_eval_statusline(text, { use_tabline = true })
  return data.width
end

---Create tabline segment for custom user specified sections
---@return integer
---@return string
---@return string
---@return integer left_width
---@return integer right_width
function M.get()
  local left_width, right_width = 0, 0
  local left = ""
  local right = ""
  ---@type table<string,function>
  local areas = config.options.custom_areas
  if areas then
    for side, section_fn in pairs(areas) do
      if type(section_fn) ~= "function" then
        utils.notify(fmt("each side should be a function but you passed in %s", vim.inspect(side)), "error")
        return 0, "", "", 0, 0
      end
      -- if the user doesn't specify a background use the default
      local hls = config.highlights or {}
      local bg = hls.fill and hls.fill.bg or nil
      local ok, section = pcall(section_fn)
      if ok and section and not vim.tbl_isempty(section) then
        for i, item in ipairs(section) do
          if item.text and type(item.text) == "string" then
            local hl = create_hl(i, side, item, bg)
            local width = get_size(item.text)
            if side == "left" then
              left_width = left_width + width
              left = left .. hl .. item.text
            else
              right_width = right_width + width
              right = right .. hl .. item.text
            end
          end
        end
      end
    end
  end
  return left_width + right_width, left, right, left_width, right_width
end

return M
