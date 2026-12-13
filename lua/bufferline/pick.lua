local lazy = require("bufferline.lazy")
local state = lazy.require("bufferline.state") ---@module "bufferline.state"
local ui = lazy.require("bufferline.ui") ---@module "bufferline.ui"
local config = lazy.require("bufferline.config") ---@module "bufferline.config"

local M = {}

local fn = vim.fn
local strwidth = vim.api.nvim_strwidth

-- Letter reservations last for one collection. Claim a filename's initial
-- when available, then fall back to the first free letter in the alphabet.
M.current = {}
local alphabet, letters, next_letter

function M.reset()
  M.current = {}
  next_letter = 1
  if alphabet ~= config.options.pick.alphabet then
    alphabet = config.options.pick.alphabet
    letters = fn.split(alphabet, [[\zs]])
  end
end

-- With more entries than letters, reserve the alphabet around the
-- active entry. Off-screen entries must not consume every available key.
function M.prioritize(items, index)
  if #items <= #letters and not vim.tbl_contains(items, function(e) return not e.letter end, { predicate = true }) then
    return
  end
  M.reset()
  local first = math.max(1, math.min(#items - #letters + 1, (index or #items) - math.floor(#letters / 2)))
  for i, item in ipairs(items) do
    item.letter = i >= first and i < first + #letters and M.get(item) or nil
  end
end

---@param func fun(id: number)
function M.choose_then(func)
  if state.is_picking or vim.o.showtabline == 0 then return end
  local options = config.options
  local origin = vim.api.nvim_get_current_tabpage()
  state.is_picking = true
  local ok, target = pcall(function()
    -- Show keys before reading input, including when a key is already queued.
    vim.cmd.redrawtabline()
    local shown = {}
    for _, item in ipairs(state.visible_components) do
      if item.letter then shown[item.letter] = item.id end
    end
    if not next(shown) then return end
    local char = fn.getchar()
    if type(char) ~= "number" or char == 27 or char == 3 then return end
    local letter = fn.nr2char(char)
    for _, item in ipairs(state.visible_components) do
      if item.letter == letter and item.id == shown[letter] then return item.id end
    end
  end)
  state.is_picking = false
  ui.refresh()
  if not ok or not target or config.options ~= options or origin ~= vim.api.nvim_get_current_tabpage() then return end
  if config:is_bufferline() and not require("bufferline.buffers").accepts(target) then return end
  return func(target)
end

---@param element bufferline.Tab|bufferline.Buffer
---@return string?
function M.get(element)
  local first = element.name:sub(1, 1)
  if (first:byte() or 0) >= 128 then first = fn.strcharpart(element.name, 0, 1) end
  if first ~= "" and not M.current[first] and alphabet:find(first, 1, true) then
    M.current[first] = element.id
    return first
  end
  -- Each reserved letter stays taken until reset, so a single cursor can
  -- distribute fallback keys even when hundreds of names share an initial.
  while next_letter <= #letters do
    local letter = letters[next_letter]
    next_letter = next_letter + 1
    if not M.current[letter] then
      M.current[letter] = element.id
      return letter
    end
  end
end

---@param ctx bufferline.RenderContext
---@return bufferline.Segment?
function M.component(ctx)
  local padding = require("bufferline.constants").padding

  local element = ctx.tab
  local hl = ctx.current_highlights
  local letter = element.letter

  if config.options.show_buffer_icons and element.icon then
    local spare = math.max(0, strwidth(element.icon) - strwidth(letter))
    local right = string.rep(padding, math.ceil(spare / 2))
    local left = string.rep(padding, math.floor(spare / 2))
    letter = left .. element.letter .. right
  end
  return { text = letter, highlight = hl.pick, attr = { escape = true } }
end

return M
