---@diagnostic disable: param-type-mismatch
local fn, api, map = vim.fn, vim.api, vim.keymap.set
local AUGROUP = api.nvim_create_augroup("BufferLineHover", { clear = true })
local version = vim.version()

local modes = { "n", "x", "s", "o", "i" }
local mouse_move
local timer = nil
local previous_pos = nil

local M = {}

local function on_hover(current)
  if vim.o.showtabline == 0 then return end
  if current.screenrow == 1 then
    api.nvim_exec_autocmds("User", {
      pattern = "BufferLineHoverOver",
      data = { cursor_pos = current.screencol },
    })
  elseif previous_pos and previous_pos.screenrow == 1 and current.screenrow ~= 1 then
    api.nvim_exec_autocmds("User", {
      pattern = "BufferLineHoverOut",
      data = {},
    })
  end
  previous_pos = current
end

local function cancel_timer()
  if timer and not timer:is_closing() then timer:close() end
  timer = nil
end

local function global_mapping(mode)
  for _, mapping in ipairs(api.nvim_get_keymap(mode)) do
    if mapping.lhs == "<MouseMove>" then return mapping end
  end
end

---@param conf bufferline.Config
function M.setup(conf)
  local opts = conf.options.hover
  cancel_timer()
  api.nvim_clear_autocmds({ group = AUGROUP })
  if mouse_move then
    -- A user mapping may have replaced ours since setup. Callback identity
    -- lets us release only the modes where the old handler is still installed.
    for _, mode in ipairs(modes) do
      local mapping = global_mapping(mode)
      if mapping and mapping.callback == mouse_move then vim.keymap.del(mode, "<MouseMove>") end
    end
    mouse_move = nil
    previous_pos = nil
    require("bufferline.state").set({ hovered = vim.NIL })
  end

  if not opts.enabled or version.minor < 8 or not vim.o.mousemoveevent then return end
  mouse_move = function()
    cancel_timer()
    local pending
    pending = vim.defer_fn(function()
      -- A closed timer may already have queued its Lua callback.
      if timer ~= pending then return end
      timer = nil
      local ok, pos = pcall(fn.getmousepos)
      if ok then on_hover(pos) end
    end, opts.delay or 500)
    timer = pending
    return "<MouseMove>"
  end
  for _, mode in ipairs(modes) do
    if not global_mapping(mode) then map(mode, "<MouseMove>", mouse_move, { expr = true }) end
  end
  api.nvim_create_autocmd("VimLeavePre", { group = AUGROUP, callback = cancel_timer })
end

return M
