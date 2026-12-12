-- Session files store literal names. Runtime membership uses buffer IDs and
-- also includes non-pin groups, which a restore must leave alone.
local api = vim.api
local utils = require("bufferline.utils")
local M = { id = "pinned" }
local PINNED_KEY = "BufferlinePinnedBuffers"
local PINNED_FORMAT = "bufferline-pins-v1:"

--- Store a versioned JSON list in a session-persistable string global.
function M.save(memberships)
  -- Buffer events during :source must not overwrite the incoming session data.
  if vim.g.SessionLoad then return end
  local pinned = {}
  for buf, group in pairs(memberships) do
    if group == M.id and api.nvim_buf_is_valid(buf) then
      local name = api.nvim_buf_get_name(buf)
      if name ~= "" then table.insert(pinned, name) end
    end
  end
  table.sort(pinned)
  vim.g[PINNED_KEY] = PINNED_FORMAT .. vim.json.encode(pinned)
end

local function saved_pins(value)
  if value == nil or value == "" then return {} end
  if type(value) ~= "string" then return nil end
  local names
  if value:sub(1, #PINNED_FORMAT) == PINNED_FORMAT then
    local ok, decoded = pcall(vim.json.decode, value:sub(#PINNED_FORMAT + 1))
    if not ok or type(decoded) ~= "table" or not utils.is_list(decoded) then return nil end
    names = decoded
  elseif value:find("^bufferline%-pins%-") or value:find(",", 1, true) then
    -- Legacy CSV cannot distinguish separators from commas in filenames.
    -- Never guess: a fragment may be the name of a different open buffer.
    return nil
  else
    names = { value } -- unambiguous, single-file legacy session
  end
  for _, name in ipairs(names) do
    if type(name) ~= "string" or name == "" or name:find("%z") then return nil end
  end
  return names
end

--- Replace only pin memberships, using literal names of existing buffers.
function M.restore(memberships)
  local names = saved_pins(vim.g[PINNED_KEY])
  local by_name = {}
  for _, id in ipairs(api.nvim_list_bufs()) do
    by_name[api.nvim_buf_get_name(id)] = id
  end
  for id, group in pairs(memberships) do
    if group == M.id then memberships[id] = nil end
  end
  for _, name in ipairs(names or {}) do
    local id = by_name[name]
    if id then memberships[id] = M.id end
  end
  if not names then
    utils.notify(
      "Saved pins are invalid or ambiguous legacy CSV; please pin the buffers again and save the session.",
      "warn"
    )
  end
  -- Keep valid missing names for staged loaders (e.g. scope restores hidden
  -- buffers after SessionLoadPost). A later explicit restore can resolve them.
  vim.g[PINNED_KEY] = PINNED_FORMAT .. vim.json.encode(names or {})
  require("bufferline.ui").refresh()
end

function M.setup(state)
  local group = api.nvim_create_augroup("BufferlinePins", { clear = true })
  -- Neovim 0.12 session files emit this before restoring globals. A session
  -- without pin metadata must not inherit the previous session's global.
  api.nvim_create_autocmd("SessionLoadPre", {
    group = group,
    callback = function() vim.g[PINNED_KEY] = nil end,
  })
  api.nvim_create_autocmd(
    "SessionLoadPost",
    { group = group, callback = function() M.restore(state.manual_groupings) end }
  )
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(args)
      local was_pinned = state.manual_groupings[args.buf] == M.id
      state.manual_groupings[args.buf] = nil
      if was_pinned then M.save(state.manual_groupings) end
    end,
  })
  api.nvim_create_autocmd("BufFilePost", {
    group = group,
    callback = function(args)
      if state.manual_groupings[args.buf] == M.id then M.save(state.manual_groupings) end
    end,
  })
end

return M
