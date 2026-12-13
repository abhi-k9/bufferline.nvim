local config = require("bufferline.config") ---@module "bufferline.config"

local M = {}
---------------------------------------------------------------------------//
-- Sorters
---------------------------------------------------------------------------//
local api, fn = vim.api, vim.fn

-- Resolve paths at most once per entry and sort operation. A subsequent
-- redraw can see a different working directory, name or formatter result.
local function path_comparator(mode)
  local keys = {}
  local function key(item)
    if not keys[item] then
      if mode == "extension" then
        keys[item] = fn.fnamemodify(item.name, ":e")
      else
        keys[item] = fn.fnamemodify(item.path, ":p")
      end
    end
    return keys[item]
  end
  if mode == "relative_directory" then
    return function(a, b)
      local ra, rb = key(a) ~= a.path, key(b) ~= b.path
      if ra ~= rb then return rb end
      return a.path < b.path
    end
  end
  return function(a, b) return key(a) < key(b) end
end

local function ascending_ids(elements)
  for i = 2, #elements do
    if elements[i].id < elements[i - 1].id then return false end
  end
  return true
end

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
  elseif sort_by == "extension" or sort_by == "directory" or sort_by == "relative_directory" then
    return path_comparator(sort_by)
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
    if compare and #elements > 1 and (sort_by ~= "id" or not ascending_ids(elements)) then
      table.sort(elements, compare)
    end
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
