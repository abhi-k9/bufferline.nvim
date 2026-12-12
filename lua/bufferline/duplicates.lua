local M = {}

local lazy = require("bufferline.lazy")
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local utils = require("bufferline.utils") ---@module "bufferline.utils"

-- Both collectors reset these tables before building a frame. Matching and
-- rendering then share path parts, even if a buffer was renamed between frames.
local duplicates = {}
local paths = {}

local api = vim.api

function M.reset()
  duplicates = {}
  paths = {}
end

local function path_parts(path)
  if not paths[path] then paths[path] = vim.split(path, utils.path_sep) end
  return paths[path]
end

-- Depth includes the filename. For a/src/init.lua and b/src/init.lua the first
-- difference is at depth 3, so the label needs two parent directories. Keep
-- empty path components in this comparison and cap the search at ten parts.
local function distinguishing_depth(a, b)
  local left, right = path_parts(a), path_parts(b)
  local depth = 1
  while depth < 10 and left[math.max(1, #left - depth + 1)] == right[math.max(1, #right - depth + 1)] do
    depth = depth + 1
  end
  return depth
end

-- Display uses the same parts, omitting outer empty components as trimempty does.
function M.ancestor(path, depth)
  local parts = path_parts(path)
  local first, last = 1, #parts
  while first <= last and parts[first] == "" do
    first = first + 1
  end
  while last >= first and parts[last] == "" do
    last = last - 1
  end
  return table.concat(parts, utils.path_sep, math.max(first, last - depth + 1), last - 1) .. utils.path_sep
end

-- A later match may need fewer directories than an earlier one.
local function mark_match(element, depth, identical)
  element.prefix_count = math.max(element.prefix_count or 0, depth)
  if identical then
    element.duplicated = "element"
  elseif element.duplicated ~= "element" then
    element.duplicated = "path"
  end
end

---@param elements bufferline.TabElement[]
---@return bufferline.TabElement[]
function M.mark(elements)
  local separate_groups = config.options.duplicates_across_groups == false
  for _, current in ipairs(elements) do
    if current.path ~= "" then
      -- Group IDs are strings. A single bucket also handles ungrouped tabs.
      local group = separate_groups and current.group or false
      local names = duplicates[group]
      if not names then
        names = {}
        duplicates[group] = names
      end
      local matches = names[current.name]
      if not matches then
        names[current.name] = { current }
      else
        for _, previous in ipairs(matches) do
          local identical = current.path == previous.path
          local depth = identical and 1 or distinguishing_depth(current.path, previous.path)
          mark_match(previous, depth, identical)
          mark_match(current, depth, identical)
        end
        matches[#matches + 1] = current
      end
    end
  end
  return elements
end

--- @param dir string
--- @param depth number
--- @param max_size number
local function truncate(dir, depth, max_size)
  if api.nvim_strwidth(dir) <= max_size then return dir end
  -- we truncate any section of the ancestor which is too long
  -- by dividing the allotted space for each section by the depth i.e.
  -- the amount of ancestors which will be prefixed
  local allowed_size = math.floor(max_size / depth) + 1 -- Add one to account for the path separator
  local truncated = utils.map(
    function(part) return utils.truncate_name(part, allowed_size) end,
    vim.split(dir, utils.path_sep)
  )
  return table.concat(truncated, utils.path_sep)
end

--- @param context bufferline.RenderContext
--- @return bufferline.Segment?
function M.component(context)
  local element = context.tab
  local hl = context.current_highlights
  local options = config.options
  -- there is no way to enforce a regular tab size as specified by the
  -- user if we are going to potentially increase the tab length by
  -- prefixing it with the parent dir(s)
  if element.duplicated and options.show_duplicate_prefix and not options.enforce_regular_tabs then
    local dir = element:ancestor(
      element.prefix_count,
      function(dir, depth) return truncate(dir, depth, options.max_prefix_length) end
    )
    return { text = dir, highlight = hl.duplicate, attr = { escape = true } }
  end
end

return M
