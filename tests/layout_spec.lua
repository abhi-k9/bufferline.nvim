local layout = require("bufferline.layout")

local function item(id, length)
  return {
    id = id,
    length = length,
    component = function(next_item) return { { text = id }, { text = next_item and next_item.id or "" } } end,
  }
end

local function clip(entries, active, width)
  local before, current, after = layout.sections(entries, active)
  return layout.clip(before, current, after, width, {
    left_count = 0,
    right_count = 0,
    left_element_size = 2,
    right_element_size = 2,
  })
end

describe("width clipping", function()
  it("accounts for multi-digit counts without moving the active entry", function()
    local entries = {}
    for i = 1, 401 do
      entries[i] = item(tostring(i), 5)
    end
    local segments, marker, visible = clip(entries, entries[201], 25)
    assert.same({ 199, 199 }, { marker.left_count, marker.right_count })
    assert.equals(3, #visible)
    assert.equals("201", segments[1][2].text)
    assert.equals("", segments[3][2].text)
    assert.equals(401, #entries)
  end)

  it("counts clipped jump targets without counting group labels", function()
    local label, active = item("group", 8), item("current", 8)
    label.focusable = false
    local _, marker, visible = clip({ label, item("first", 8), active }, active, 12)
    assert.same({ active }, visible)
    assert.equals(1, marker.left_count)
  end)

  it("drops markers before dropping an active entry that just fits", function()
    local active = item("current", 8)
    local entries = { item("first", 4), active, item("last", 3) }
    local _, marker, visible = clip(entries, active, 8)
    assert.same({ 0, 0 }, { marker.left_count, marker.right_count })
    assert.same({ active }, visible)
    assert.same({}, (clip(entries, active, 7)))
  end)

  it("skips collapsed entries and handles a filtered-out current buffer", function()
    local first, hidden, last = item("first", 5), item("hidden", 100), item("last", 5)
    hidden.hidden = true
    local segments, _, visible = clip({ first, hidden, last }, nil, 10)
    assert.same({ first, last }, visible)
    assert.equals("last", segments[1][2].text)
  end)
end)
