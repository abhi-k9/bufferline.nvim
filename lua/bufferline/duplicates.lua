local M = {}

local lazy = require("bufferline.lazy")
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local utils = require("bufferline.utils") ---@module "bufferline.utils"

-- Collectors reset the path cache before building a frame. Matching and
-- rendering share these parts, but a rename never reuses a stale prefix.
local paths = {}

local api = vim.api

function M.reset() paths = {} end

local function path_parts(path)
  if not paths[path] then
    -- Windows buffer names can mix the working directory's backslashes
    -- with forward slashes from a plugin. On POSIX a backslash is literal.
    local separator = utils.path_sep == "\\" and "[/\\]" or "/"
    paths[path] = vim.split(path, separator)
  end
  return paths[path]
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

-- Refine only paths that still share a suffix. A path participates in at
-- most ten passes, even if hundreds of buffers share the same display name.
-- Depth includes the filename. For a/src/init.lua and b/src/init.lua, the
-- first difference is at depth three, so both need two parent directories.
local function distinguish(candidates, depths, depth)
  local buckets = {}
  for _, path in ipairs(candidates) do
    depths[path] = depth
    if depth < 10 then
      local parts = path_parts(path)
      -- Preserve empty components and repeat the first part for short paths,
      -- just as in the original pairwise comparison.
      local key = parts[math.max(1, #parts - depth + 1)]
      local bucket = buckets[key]
      if not bucket then
        bucket = {}
        buckets[key] = bucket
      end
      bucket[#bucket + 1] = path
    end
  end
  for _, bucket in pairs(buckets) do
    if #bucket > 1 then distinguish(bucket, depths, depth + 1) end
  end
end

local function mark_bucket(matches)
  -- Two tabs can display the very same path. Distinguish that path from
  -- *other* paths once and retain the special label for identical entries.
  local distinct, counts, depths = {}, {}, {}
  for _, element in ipairs(matches) do
    local path = element.path
    if not counts[path] then distinct[#distinct + 1] = path end
    counts[path] = (counts[path] or 0) + 1
  end
  if #distinct > 1 then distinguish(distinct, depths, 1) end
  for _, element in ipairs(matches) do
    element.duplicated = counts[element.path] > 1 and "element" or "path"
    element.prefix_count = depths[element.path] or 1
  end
end

---@param elements bufferline.TabElement[]
---@return bufferline.TabElement[]
function M.mark(elements)
  local separate_groups = config.options.duplicates_across_groups == false
  local groups = {}
  for _, element in ipairs(elements) do
    if element.path ~= "" then
      -- Group IDs are strings. A false key also handles ungrouped tabs.
      local group = separate_groups and element.group or false
      local names = groups[group]
      if not names then
        names = { first = {}, matches = {} }
        groups[group] = names
      end
      -- Most labels are unique. Keep the first entry directly and only
      -- allocate a list when a second entry needs a distinguishing prefix.
      local name = element.name
      local first = names.first[name]
      if not first then
        names.first[name] = element
      else
        local matches = names.matches[name]
        if not matches then
          matches = { first }
          names.matches[name] = matches
        end
        matches[#matches + 1] = element
      end
    end
  end
  for _, names in pairs(groups) do
    for _, matches in pairs(names.matches) do
      mark_bucket(matches)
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
  -- Separators and wide ellipses also consume cells. Very deep paths may
  -- not fit even after abbreviating each component independently.
  return utils.truncate_name(table.concat(truncated, utils.path_sep), max_size)
end

--- @param context bufferline.RenderContext
--- @return bufferline.Segment?
function M.component(context)
  local element = context.tab
  local hl = context.current_highlights
  local options = context.options or config.options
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
