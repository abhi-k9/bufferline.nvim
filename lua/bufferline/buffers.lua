local lazy = require("bufferline.lazy")
local groups = lazy.require("bufferline.groups") ---@module "bufferline.groups"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local pick = require("bufferline.pick") ---@module "bufferline.pick"
local duplicates = require("bufferline.duplicates") ---@module "bufferline.duplicates"
local diagnostics = require("bufferline.diagnostics") ---@module "bufferline.diagnostics"
local models = require("bufferline.models") ---@module "bufferline.models"

local order = require("bufferline.order")
local sorters = require("bufferline.sorters")
local M = {}

local api = vim.api

-- Place saved IDs first and append newly listed buffers in collection order.
-- Sorting unknown IDs with an equal rank used to scramble their relative order.
local function get_updated_buffers(ids, saved)
  if not saved then return ids end
  local pending, result = {}, {}
  for _, id in ipairs(ids) do
    pending[id] = true
  end
  for _, id in ipairs(saved) do
    if pending[id] then
      result[#result + 1] = id
      pending[id] = nil
    end
  end
  for _, id in ipairs(ids) do
    if pending[id] then result[#result + 1] = id end
  end
  return result
end

--- Each callback sees the same full candidate list, including earlier rejections.
---@param buf_nums integer[]
---@param callback fun(buf: integer, bufs: integer[]): boolean
---@return integer[]
function M.filter(buf_nums, callback)
  if type(callback) ~= "function" then return buf_nums end
  -- A tab may contain several windows showing the same buffer. Preserve
  -- the window list for formatters but ask the filter only once per ID.
  local filtered, accepted = {}, {}
  for _, buf in ipairs(buf_nums) do
    if accepted[buf] == nil then accepted[buf] = not not callback(buf, buf_nums) end
    if accepted[buf] then table.insert(filtered, buf) end
  end
  return filtered
end

-- Revalidate a single delayed action against the live tab scope.
function M.accepts(id)
  if type(id) ~= "number" or id <= 0 or not api.nvim_buf_is_valid(id) or not vim.bo[id].buflisted then return false end
  local filter = config.options.custom_filter
  if type(filter) ~= "function" then return true end
  return filter(id, utils.get_valid_buffers()) and api.nvim_buf_is_valid(id) and vim.bo[id].buflisted
end

---Return a list of the buffers open in nvim as Components
---@param listed_buffers? integer[]
---@param buffers_snapshot? integer[]
---@return bufferline.Buffer[], bufferline.SorterOptions
function M.get_components(listed_buffers, buffers_snapshot)
  local sorting = order.sort_options()
  local options = config.options
  local buf_nums = listed_buffers or utils.get_valid_buffers()
  buf_nums = M.filter(buf_nums, options.custom_filter)
  buf_nums = get_updated_buffers(buf_nums, sorting.custom_sort)

  pick.reset()
  duplicates.reset()
  ---@type bufferline.Buffer[]
  local components = {}
  local all_diagnostics = diagnostics.get(options, buffers_snapshot)
  local Buffer = models.Buffer
  for _, buf_id in ipairs(buf_nums) do
    -- A user filter or formatter can wipe a later candidate.
    if api.nvim_buf_is_valid(buf_id) then
      local i = #components + 1
      local buf = Buffer:new({
        path = api.nvim_buf_get_name(buf_id),
        id = buf_id,
        ordinal = i,
        number_ordinal = i,
        diagnostics = all_diagnostics[buf_id],
        name_formatter = options.name_formatter,
      }, options)
      buf.letter = pick.get(buf)
      buf.group = groups.set_id(buf)
      if api.nvim_buf_is_valid(buf_id) then components[i] = buf end
    end
  end

  return duplicates.mark(components), sorting
end

-- Commands and redraws must group and sort the same live snapshot.
function M.collect(listed_buffers, buffers_snapshot)
  local components, sorting = M.get_components(listed_buffers, buffers_snapshot)
  return groups.render(components, sorters.new(sorting))
end

return M
