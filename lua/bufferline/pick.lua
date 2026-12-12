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

-- Prompts user to select a buffer then applies a function to the buffer
---@param func fun(id: number)
function M.choose_then(func)
  state.is_picking = true
  ui.refresh()
  -- NOTE: handle keyboard interrupts by catching any thrown errors
  local ok, char = pcall(fn.getchar)
  -- Restore normal rendering before a user-supplied action can throw or
  -- change the active mode. Special keys from getchar() are strings.
  state.is_picking = false
  ui.refresh()
  if not ok or type(char) ~= "number" then return end
  local letter = fn.nr2char(char)
  for _, element in ipairs(state.components) do
    if letter == element.letter then return func(element.id) end
  end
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
