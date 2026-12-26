-- Scope (or another visibility provider) decides which buffers are listed.
-- Bufferline only ranks those IDs. A tab variable belongs to its handle, so
-- :tabmove, closing tabs and reloading the plugin need no index maintenance.
local api = vim.api
local config = require("bufferline.config")
local utils = require("bufferline.utils")
local state = require("bufferline.lazy").require("bufferline.state")
local positions = require("bufferline.constants").positions_key
local tab_positions = "BufferlineTabPositions"
local M = {}

local function insertion_mode()
  local sort = config.options.sort_by
  return config.options.tab_local_order and (sort == "insert_at_end" or sort == "insert_after_current")
end

-- Take one snapshot before filters or formatters run. A new tab must never
-- use the previous tab's render as its insertion history, even for shared IDs.
function M.sort_options()
  if not config.options.tab_local_order then
    return {
      custom_sort = state.custom_sort,
      current_index = state.current_element_index,
      prev_components = state.components,
    }
  end
  local order = vim.t.bufferline_order
  if not order then return {} end
  if insertion_mode() then return { prev_ids = order.ids, current_index = order.current } end
  return { custom_sort = order.manual and order.ids or nil }
end

-- A filter or collapsed group can hide entries during a move. Rewrite only
-- the participating slots and keep hidden IDs in this tab's order alone.
local function replace_visible(previous, ids)
  local visible = {}
  for _, id in ipairs(ids) do
    visible[id] = true
  end
  local next_id = 1
  for i, id in ipairs(previous) do
    if visible[id] then
      previous[i] = ids[next_id]
      next_id = next_id + 1
    end
  end
  return vim.list_extend(previous, ids, next_id)
end

-- Insertion sort needs the previous focusable order of this tab, including
-- after an explicit move. Keep IDs only, never render objects or closures.
local function store(ids, manual)
  local previous = vim.t.bufferline_order
  if previous and previous.manual then
    ids = replace_visible(previous.ids, ids)
    manual = true
  end
  local current
  if config.options.sort_by == "insert_after_current" then
    local buf = api.nvim_get_current_buf()
    current = select(2, utils.find(function(id) return id == buf end, ids))
  end
  vim.t.bufferline_order = { ids = ids, manual = manual, current = current }
end

function M.record_frame(elements)
  if insertion_mode() then store(utils.get_ids(elements), false) end
end

function M.set(elements)
  local ids = utils.get_ids(elements)
  if config.options.tab_local_order then
    store(ids, true)
  else
    state.custom_sort = ids
  end
  -- Keep the original single-list format readable by older versions.
  if config.options.persist_buffer_sort then utils.save_positions(ids) end
end

-- Scope unlists on TabLeave, which fires BufDelete *after* clearing
-- buflisted. Native deletion fires before unlisting. A wipe of an already
-- hidden buffer may skip BufDelete entirely.
local function membership_changed(event)
  state.rendered_tab = nil
  if event.event == "BufDelete" and vim.fn.buflisted(event.buf) == 0 then return end
  local global = state.custom_sort
  if global then
    local _, index = utils.find(function(id) return id == event.buf end, global)
    if index then table.remove(global, index) end
    if #global == 0 then state.custom_sort = nil end
  end
  for _, tab in ipairs(api.nvim_list_tabpages()) do
    local order = vim.t[tab].bufferline_order
    for i, id in ipairs(order and order.ids or {}) do
      if id == event.buf then
        table.remove(order.ids, i)
        if order.current and i < order.current then order.current = order.current - 1 end
        vim.t[tab].bufferline_order = #order.ids > 0 and order or nil
        break
      end
    end
  end
end

-- Handles and buffer numbers are process-local. Only at the session boundary
-- do we use display order and literal filenames. Empty rows keep tabs aligned.
function M.save()
  if not config.options.persist_buffer_sort then return end
  local rows, fallback = {}, nil
  if config.options.tab_local_order then
    for i, tab in ipairs(api.nvim_list_tabpages()) do
      local order = vim.t[tab].bufferline_order
      rows[i] = order and order.manual and utils.position_paths(order.ids) or {}
      if #rows[i] > 0 and not fallback then fallback = rows[i] end
    end
    -- A closed tab must not seed a future session via the legacy fallback.
    vim.g[positions] = fallback and vim.json.encode(fallback) or nil
  end
  vim.g[tab_positions] = fallback and vim.json.encode(rows) or nil
end

function M.restore()
  state.rendered_tab = nil
  local saved = vim.g[tab_positions]
  local tabs = api.nvim_list_tabpages()
  local rows
  if type(saved) == "string" then
    local ok, decoded = pcall(vim.json.decode, saved)
    if ok and type(decoded) == "table" and vim.islist(decoded) and #decoded == #tabs then rows = decoded end
  end
  -- A staged loader can call restore_order() again after creating hidden
  -- buffers. Leave the incoming strings intact and rebuild the ID map.
  local by_name = rows and utils.buffers_by_name() or nil
  local ids = utils.restore_positions(by_name)
  state.custom_sort = ids and #ids > 0 and ids or nil
  for i, tab in ipairs(tabs) do
    -- Legacy sessions have a single order. Each tab gets an independent
    -- copy and the collector intersects it with the live listed buffers.
    local order = config.options.tab_local_order and saved == nil and state.custom_sort or nil
    if rows then order = utils.resolve_positions(rows[i], by_name) end
    vim.t[tab].bufferline_order = order and #order > 0 and { ids = order, manual = true } or nil
  end
end

function M.setup(group, options, restore)
  api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, { group = group, callback = membership_changed })
  if not options.persist_buffer_sort then return end
  if vim.fn.exists("##SessionWritePre") == 1 then
    api.nvim_create_autocmd("SessionWritePre", { group = group, callback = M.save })
  end
  api.nvim_create_autocmd("SessionLoadPre", {
    group = group,
    callback = function()
      vim.g[positions], vim.g[tab_positions] = nil, nil
    end,
  })
  api.nvim_create_autocmd("SessionLoadPost", { group = group, callback = restore })
end

return M
