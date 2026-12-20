-- A component is a short list of styled segments. Keep text unescaped while
-- measuring cells and escape literal '%' only when writing tabline syntax.
local M = {}
local highlights = require("bufferline.lazy").require("bufferline.highlights")
local strwidth = vim.api.nvim_strwidth

---@param segment? bufferline.Segment
---@param id string
---@return bufferline.Segment?
function M.set_id(segment, id)
  if segment then
    segment.attr = segment.attr or {}
    segment.attr.__id = id
  end
  return segment
end

function M.has_text(segment) return segment and segment.text ~= nil and segment.text ~= "" end

-- Some callers supply a list of glyphs as a single indicator.
local function text_of(text) return type(text) == "table" and table.concat(text) or tostring(text) end

---@param parts bufferline.Segment[]
---@return integer
function M.width(parts)
  -- Optional segments leave holes in the array before assembly.
  local sum = 0
  for _, part in pairs(parts) do
    if M.has_text(part) then sum = sum + strwidth(text_of(part.text)) end
  end
  return sum
end

-- Diagnostics and group markers can recolor an earlier segment. Resolve those
-- overrides before emitting text. The last extension for a given ID wins.
---@param out string[]
---@param parts? bufferline.Segment[]
function M.append(out, parts)
  if not parts then return end
  local overrides, globals
  for _, part in ipairs(parts) do
    local attr = part.attr
    if attr and attr.extends then
      overrides = overrides or {}
      for _, target in ipairs(attr.extends) do
        overrides[target.id] = target.highlight or part.highlight
      end
    end
    if attr and attr.global then
      globals = globals or {}
      globals[#globals + 1] = attr
    end
  end

  -- Global click handlers enclose the entire component, with later wrappers
  -- on the outside. Local handlers enclose just one segment's text.
  if globals then
    for i = #globals, 1, -1 do
      out[#out + 1] = globals[i].prefix
    end
  end
  for _, part in ipairs(parts) do
    local attr = part.attr
    -- Custom separators may reuse a segment across groups or redraws.
    local highlight = overrides and attr and overrides[attr.__id] or part.highlight
    if highlight then out[#out + 1] = highlights.hl(highlight) end
    if attr and not attr.global then out[#out + 1] = attr.prefix end
    if M.has_text(part) then
      local text = text_of(part.text)
      if attr and attr.escape then text = text:gsub("%%", "%%%%") end
      out[#out + 1] = text
    end
    if attr and not attr.global then out[#out + 1] = attr.suffix end
  end
  if globals then
    for _, attr in ipairs(globals) do
      out[#out + 1] = attr.suffix
    end
  end
end

return M
