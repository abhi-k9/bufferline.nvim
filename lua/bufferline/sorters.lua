local config = require("bufferline.config") ---@module "bufferline.config"

local M = {}
---------------------------------------------------------------------------//
-- Sorters
---------------------------------------------------------------------------//
local api, fn = vim.api, vim.fn

---@param path string
local function full_path(path) return fn.fnamemodify(path, ":p") end

---@param path string
local function is_relative_path(path) return full_path(path) ~= path end

---@type bufferline.Sorter
local function sort_by_extension(a, b) return fn.fnamemodify(a.name, ":e") < fn.fnamemodify(b.name, ":e") end

---@type bufferline.Sorter
local function sort_by_relative_directory(a, b)
  local ra = is_relative_path(a.path)
  local rb = is_relative_path(b.path)
  if ra and not rb then return false end
  if rb and not ra then return true end
  return a.path < b.path
end

---@type bufferline.Sorter
local function sort_by_directory(a, b) return full_path(a.path) < full_path(b.path) end

---@type bufferline.Sorter
local function sort_by_id(a, b)
  if not a and b then
    return true
  elseif a and not b then
    return false
  end
  return a.id < b.id
end

-- Capture membership once per render, including when groups sort separately.
local function sort_by_tabs()
  local ranks = {}
  for _, tab in ipairs(fn.gettabinfo()) do
    local buffers = fn.tabpagebuflist(tab.tabnr)
    if buffers ~= 0 then
      -- A buffer displayed in several tabs historically takes the last tab's rank.
      for _, id in ipairs(buffers) do
        ranks[id] = tab.tabnr
      end
    end
  end
  local function rank(id)
    if ranks[id] == nil then ranks[id] = next(fn.win_findbuf(id)) and 0 or math.huge end
    return ranks[id]
  end
  return function(a, b) return rank(a.id) < rank(b.id) end
end

local function previous_indices(components)
  local indices = {}
  for index, item in ipairs(components or {}) do
    indices[item.id] = index
  end
  return indices
end

-- Insertion modes compare against the previous frame's focusable order. Two
-- newly seen entries use their IDs as a tie-breaker until both have positions.
local function comparator(sort_by, opts)
  if sort_by == "insert_after_current" then
    local indices = previous_indices(opts.prev_components)
    local current = opts.current_index or 1
    return function(a, b)
      local ai, bi = indices[a.id], indices[b.id]
      if ai and bi then return ai < bi end
      if ai then return ai <= current end
      if bi then return current < bi end
      return a.id < b.id
    end
  elseif sort_by == "insert_at_end" then
    local indices = previous_indices(opts.prev_components)
    return function(a, b)
      local ai, bi = indices[a.id], indices[b.id]
      if ai and bi then return ai < bi end
      if ai or bi then return ai ~= nil end
      return a.id < b.id
    end
  elseif sort_by == "tabs" then
    if not config:is_tabline() then return sort_by_tabs() end
    return function(a, b) return api.nvim_tabpage_get_number(a.id) < api.nvim_tabpage_get_number(b.id) end
  elseif sort_by == "extension" then
    return sort_by_extension
  elseif sort_by == "directory" then
    return sort_by_directory
  elseif sort_by == "relative_directory" then
    return sort_by_relative_directory
  elseif sort_by == "id" then
    return sort_by_id
  elseif type(sort_by) == "function" then
    return sort_by
  end
end

---@param opts bufferline.SorterOptions
function M.new(opts)
  local sort_by = opts.sort_by or config.options.sort_by
  if opts.custom_sort or sort_by == "none" then
    return function(list) return list end
  end
  local compare = comparator(sort_by, opts)
  return function(elements)
    if compare then table.sort(elements, compare) end
    for index, buf in ipairs(elements) do
      buf.ordinal = index
    end
    return elements
  end
end

---@param elements bufferline.TabElement[]
---@param opts bufferline.SorterOptions?
function M.sort(elements, opts) return M.new(opts or {})(elements) end

return M
