local lazy = require("bufferline.lazy")
local constants = lazy.require("bufferline.constants") ---@module "bufferline.constants"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"

local M = {}

local fn, api = vim.fn, vim.api
local strwidth = api.nvim_strwidth

function M.is_test()
  ---@diagnostic disable-next-line: undefined-global
  return __TEST
end

---Takes a list of items and runs the callback
---on each updating the initial value
---@generic T, S
---@param callback fun(accum:S, item: T, key: integer|string): S
---@param list table<integer|string, T>
---@param accum S
---@return S
---@overload fun(callback: fun(accum: any, item: any, key: (integer|string)): any, list: any[]): any
function M.fold(callback, list, accum)
  assert(callback, "a callback must be passed to fold")
  if type(accum) == "function" and type(callback) == "table" then
    list, callback, accum = callback, accum, {}
  end
  accum = accum or {}
  for i, v in pairs(list) do
    accum = callback(accum, v, i)
  end
  return accum
end

--- Sum the display widths of text fragments in screen cells.
---@vararg string
---@return integer
function M.measure(...)
  return M.fold(function(accum, item) return accum + strwidth(tostring(item)) end, { ... }, 0)
end

---@generic T, U
---@param callback fun(item: T, index: integer): U
---@param list T[]
---@return U[]
function M.map(callback, list)
  local accum = {}
  for index, item in ipairs(list) do
    accum[index] = callback(item, index)
  end
  return accum
end

--- Search for an item in a list like table returning the item and its index
--- if the predicate returns true for the item
---@generic T
---@param list T[]
---@param callback fun(item: T, index: number): boolean
---@return T?, number?
function M.find(callback, list)
  for i, v in ipairs(list) do
    if callback(v, i) then return v, i end
  end
end

---Execute a callback for each item or only those that match if a matcher is passed
---@generic T
---@param list T[]
---@param callback fun(item: T)
---@param matcher (fun(item: T):boolean)?
function M.for_each(callback, list, matcher)
  for _, item in ipairs(list) do
    if not matcher or matcher(item) then callback(item) end
  end
end

--- Map in both directions, for example between severity codes and names.
--- @generic K,V
--- @param tbl table<K,V>
--- @return table<K|V,K|V>
function M.tbl_add_reverse_lookup(tbl)
  local ret = {}
  for k, v in pairs(tbl) do
    ret[k] = v
    ret[v] = k
  end

  return ret
end

M.path_sep = fn.has("win32") == 1 and "\\" or "/"

---@return integer
function M.get_buf_count() return #M.get_valid_buffers() end

---@param buffers? integer[]
---@return integer[]
function M.get_valid_buffers(buffers)
  -- getbufinfo also copies every buffer's variables, marks and windows.
  -- Scope changes buflisted on tab switches, so take a fresh snapshot.
  local valid_bufs, opts = {}, {}
  for _, buf in ipairs(buffers or api.nvim_list_bufs()) do
    opts.buf = buf
    if api.nvim_get_option_value("buflisted", opts) then valid_bufs[#valid_bufs + 1] = buf end
  end
  return valid_bufs
end

---@return integer
function M.get_tab_count() return fn.tabpagenr("$") end

function M.close_tab(tabhandle)
  if not api.nvim_tabpage_is_valid(tabhandle) or #api.nvim_list_tabpages() == 1 then return end
  vim.cmd("tabclose " .. api.nvim_tabpage_get_number(tabhandle))
end

--- Wrapper around `vim.notify` that adds message metadata
---@param msg string | string[]
---@param level "error" | "warn" | "info" | "debug" | "trace"
function M.notify(msg, level, opts)
  opts = opts or {}
  level = vim.log.levels[level:upper()]
  if type(msg) == "table" then msg = table.concat(msg, "\n") end
  local nopts = { title = "Bufferline" }
  if opts.once then
    return vim.schedule(function() vim.notify_once(msg, level, nopts) end)
  end
  vim.schedule(function() vim.notify(msg, level, nopts) end)
end

--- Index literal names, including unlisted buffers awaiting session restore.
--- A pattern lookup can resolve a missing path such as a[x] to an unrelated ax.
---@return table<string, integer>
function M.buffers_by_name()
  local names = {}
  for _, id in ipairs(api.nvim_list_bufs()) do
    local name = api.nvim_buf_get_name(id)
    if name ~= "" then names[name] = id end
  end
  return names
end

--- Resolve saved filenames to this process's buffer IDs, including unlisted
--- buffers. Keep the saved names intact for a later staged session restore.
---@return number[]?
function M.restore_positions(by_name)
  local str = vim.g[constants.positions_key]
  if type(str) ~= "string" then return nil end
  local ok, paths = pcall(vim.json.decode, str)
  if not ok then return nil end
  return M.resolve_positions(paths, by_name)
end

-- Share a single name index across tabs, but deduplicate within each row:
-- a buffer can legitimately have a different position in another tab.
function M.resolve_positions(paths, by_name)
  if type(paths) ~= "table" or not M.is_list(paths) or #paths == 0 then return nil end
  by_name = by_name or M.buffers_by_name()
  local ids, seen = {}, {}
  for _, path in ipairs(paths) do
    if type(path) ~= "string" or path:find("%z") then return nil end
    local id = by_name[path]
    if id and not seen[id] then
      ids[#ids + 1] = id
      seen[id] = true
    end
  end
  return ids
end

---@param ids number[]
function M.position_paths(ids)
  local paths = {}
  for _, id in ipairs(ids) do
    if api.nvim_buf_is_valid(id) then
      local name = api.nvim_buf_get_name(id)
      if name ~= "" then table.insert(paths, name) end
    end
  end
  return paths
end

function M.save_positions(ids) vim.g[constants.positions_key] = vim.json.encode(M.position_paths(ids)) end

--- @param elements bufferline.TabElement[]
--- @return number[]
function M.get_ids(elements)
  return vim.tbl_map(function(item) return item.id end, elements)
end

---Get an icon for a filetype using either nvim-web-devicons or vim-devicons
---if using the lua plugin this also returns the icon's highlights
---@param opts bufferline.IconFetcherOpts
---@return string, string?
function M.get_icon(opts)
  local user_func = config.options.get_element_icon
  if user_func and vim.is_callable(user_func) then
    local icon, hl = user_func(opts)
    if icon then return icon, hl end
  end

  if not config.options.show_buffer_icons then return "", "" end
  local loaded, webdev_icons = pcall(require, "nvim-web-devicons")
  if opts.directory then
    local hl = loaded and "DevIconDefault" or nil
    return constants.FOLDER_ICON, hl
  end

  if not loaded then
    -- Keep the Vimscript provider usable without loading a Lua icon plugin.
    if fn.exists("*WebDevIconsGetFileTypeSymbol") > 0 then return fn.WebDevIconsGetFileTypeSymbol(opts.path), "" end
    return "", ""
  end
  -- Terminal names contain a command and working directory. Use the buffer
  -- type as the extension so a command ending in ".lua" cannot select its icon.
  if opts.type == "terminal" then return webdev_icons.get_icon("", "terminal", { default = true }) end

  local icon, hl = webdev_icons.get_icon(opts.filename or fn.fnamemodify(opts.path, ":t"), nil, {
    default = true,
  })

  if not icon then return "", "" end
  return icon, hl
end

-- strcharpart(..., true) keeps composing marks with their base. Search
-- by character count, but accept a prefix only by its measured cell width.
local function truncate_by_cell(str, limit)
  local low, high = 0, limit
  while low < high do
    local mid = math.ceil((low + high) / 2)
    if strwidth(fn.strcharpart(str, 0, mid, true)) <= limit then
      low = mid
    else
      high = mid - 1
    end
  end
  return fn.strcharpart(str, 0, low, true)
end

---@param name string
---@param word_limit integer
---@param measure? fun(name: string): integer Reuse a frame's cell measurement when available.
---@return string
function M.truncate_name(name, word_limit, measure)
  if word_limit <= 0 then return "" end
  if (measure or strwidth)(name) <= word_limit then return name end
  local ellipsis = constants.ELLIPSIS
  local budget = word_limit - strwidth(ellipsis)
  if budget < 0 then return "." end
  -- Drop only the final extension, never a matching substring in the stem.
  local ext = fn.fnamemodify(name, ":e")
  if ext:match("^%w+$") then
    local stem = name:sub(1, -#ext - 2)
    if strwidth(stem) <= budget then return stem .. ellipsis end
  end
  return truncate_by_cell(name, budget) .. ellipsis
end

-- Optional UI segments can leave holes in the array before filtering.
M.is_list = vim.isarray

return M
