-- Run a fresh headless Neovim for each cell. See diagnostic_bench.md for commands.
-- nvim --headless -u NONE -i NONE -l tests/manual/diagnostic_bench.lua . 1000 live steady
local root, size, mode, scenario = assert(arg[1]), assert(tonumber(arg[2])), arg[3], arg[4] or "steady"
assert(size > 2 and size % 1 == 0)
assert(mode == "live" or mode == "cached" or mode == "off")
assert(
  vim.tbl_contains(
    { "steady", "disabled", "updates", "mixed", "sparse", "collapsed", "namespace", "reset", "delete", "restore" },
    scenario
  )
)
vim.opt.runtimepath:prepend(root)
vim.o.columns, vim.o.swapfile, vim.o.hidden = 120, false, true
local api, diag = vim.api, vim.diagnostic
diag.config({ signs = false, underline = false, virtual_text = false, virtual_lines = false })
local ids, owners = { api.nvim_get_current_buf() }, {}
local disabled = {}
local ns = api.nvim_create_namespace("bench")
local extra = api.nvim_create_namespace("second")
local levels = { "error", "warning", "info", "hint" }
local middle = math.ceil(size / 2)

-- diagnostic.set annotates objects in place. Never reuse a batch or an item.
local function batch(n, severity)
  local items = {}
  for i = 1, n do
    items[i] = { lnum = 0, col = 0, message = "probe", severity = severity or (i % 4 + 1) }
  end
  return items
end

for i = 1, size do
  local id = ids[i] or api.nvim_create_buf(true, false)
  ids[i] = id
  api.nvim_buf_set_name(id, ("probe/file-%04d.lua"):format(i))
  if scenario ~= "sparse" or i == middle then
    owners[id] = 0
    if scenario == "mixed" then
      diag.set(ns, id, batch(60, 2))
      diag.set(extra, id, batch(40, 1))
      if i % 2 == 0 then
        disabled[id] = true
        diag.enable(false, { ns_id = extra, bufnr = id })
      end
    else
      diag.set(ns, id, batch(100))
    end
  end
end
api.nvim_set_current_buf(ids[middle])
if scenario == "disabled" then diag.enable(false, { ns_id = ns }) end
for _, item in ipairs(diag.get()) do
  owners[item.bufnr] = owners[item.bufnr] + 1
end
for _, count in pairs(owners) do
  assert(count == 100, "diagnostics shared between buffers")
end
assert(vim.tbl_count(owners) == (scenario == "sparse" and 1 or size))

local line = require("bufferline")
local state = require("bufferline.state")
local opts = {
  show_buffer_icons = false,
  always_show_bufferline = false,
  diagnostics = mode ~= "off" and "nvim_lsp" or false,
  diagnostics_cache = mode == "cached",
  diagnostics_indicator = function(count, level) return level:sub(1, 1) .. count end,
}
if scenario == "collapsed" then
  opts.groups =
    { items = {
      { name = "Hidden", hidden = true, matcher = function(b) return b.id ~= ids[middle] end },
    } }
end
line.setup({ options = opts })

local pins, order
if scenario == "restore" then
  line.toggle_pin(ids[size])
  pins = vim.g.BufferlinePinnedBuffers
  order = vim.json.encode({ api.nvim_buf_get_name(ids[middle]) })
end

local function stats(values)
  table.sort(values)
  return {
    median_ms = values[math.ceil(#values / 2)],
    p95_ms = values[math.ceil(0.95 * #values)],
    min_ms = values[1],
    max_ms = values[#values],
  }
end

-- Time just the expression. For a producer that replaces one batch every
-- frame also report the total time including publication/event handling.
local draws, totals = {}, {}
local function publish(i)
  local id = ids[middle]
  if scenario == "updates" then
    diag.set(ns, id, batch(100, i % 4 + 1))
  elseif scenario == "namespace" then
    diag.set(extra, id, batch(7, 1))
    diag.enable(i % 2 == 0, { bufnr = id, ns_id = extra })
  elseif scenario == "reset" then
    if i % 2 == 1 then
      diag.reset(nil, id)
    else
      diag.set(ns, id, batch(100))
    end
  elseif scenario == "delete" then
    -- Replace a non-current buffer with a new ID at the same path.
    local old = ids[1]
    local name = api.nvim_buf_get_name(old)
    api.nvim_buf_delete(old, { force = true })
    ids[1] = api.nvim_create_buf(true, false)
    api.nvim_buf_set_name(ids[1], name)
    owners[old], owners[ids[1]] = nil, 100
    diag.set(ns, ids[1], batch(100, 3))
  elseif scenario == "restore" then
    -- Exercise the same session hooks as a staged loader without reading a
    -- user's session file. Set up pin and order globals between the events.
    api.nvim_exec_autocmds("SessionLoadPre", {})
    vim.g.BufferlinePinnedBuffers = pins
    vim.g[require("bufferline.constants").positions_key] = order
    diag.set(ns, id, batch(100, i % 4 + 1))
    api.nvim_exec_autocmds("SessionLoadPost", {})
  end
end
local last
for i = 1, 30 do
  local start = vim.uv.hrtime()
  publish(i)
  local draw = vim.uv.hrtime()
  last = nvim_bufferline()
  local finish = vim.uv.hrtime()
  if i > 5 then
    draws[#draws + 1] = (finish - draw) / 1e6
    totals[#totals + 1] = (finish - start) / 1e6
  end
  if scenario == "restore" then
    assert(line.is_pinned(ids[size]) and state.components[1].id == ids[size])
    assert(state.components[2].id == ids[middle])
  end
  if mode ~= "off" then
    local current = state.components[state.current_element_index].diagnostics
    if scenario == "updates" or scenario == "restore" then
      assert(current.errors[levels[i % 4 + 1]] == 100)
    elseif scenario == "namespace" then
      assert(current.count == (i % 2 == 0 and 107 or 100))
    elseif scenario == "reset" then
      assert(current.count == (i % 2 == 0 and 100 or 0))
    elseif scenario == "delete" then
      local newest = state.components[size]
      assert(newest.id == ids[1] and newest.diagnostics.errors.info == 100)
    end
  end
end

assert(#state.components == (scenario == "collapsed" and 1 or size))
for _, item in ipairs(state.__components) do
  if item.focusable ~= false then
    local summary, id = item.diagnostics, item.id
    local expected = 100
    if mode == "off" or scenario == "disabled" or not owners[id] then
      expected = 0
    elseif scenario == "namespace" and id == ids[middle] then
      expected = 107
    elseif scenario == "mixed" and disabled[id] then
      expected = 60
    end
    assert(summary.count == expected, ("invalid count on buffer %d"):format(id))
  end
end

-- Optionally sample phase boundaries in a second pass. Avoid wrapping
-- per-entry functions, which would add thousands of timer calls per frame.
local function profile()
  assert(scenario == "steady", "use profile with steady")
  local phases, restore = {}, {}
  local function observe(name, key)
    local module = require("bufferline." .. name)
    local original = module[key]
    local times = {}
    phases[key] = times
    module[key] = function(...)
      local start = vim.uv.hrtime()
      local a, b, c = original(...)
      times[#times + 1] = (vim.uv.hrtime() - start) / 1e6
      return a, b, c
    end
    restore[#restore + 1] = function() module[key] = original end
  end
  observe("diagnostics", "get")
  observe("buffers", "get_components")
  observe("groups", "render")
  observe("layout", "sections")
  observe("layout", "clip")
  observe("ui", "tabline")
  for _ = 1, 25 do
    assert(nvim_bufferline() == last)
  end
  for _, reset in ipairs(restore) do
    reset()
  end
  for _, times in pairs(phases) do
    assert(#times == 25)
  end
  return phases
end
local phases = arg[5] == "profile" and profile() or nil

-- Instrument a separate, equivalent redraw. Wrappers and GC control never
-- run inside a timed sample. Lua heap deltas exclude Neovim's C allocations.
publish(30)
local calls = {}
local function track(module, key)
  local original = module[key]
  calls[key] = 0
  module[key] = function(...)
    calls[key] = calls[key] + 1
    return original(...)
  end
  return function() module[key] = original end
end
local restore = {
  track(diag, "get"),
  track(diag, "count"),
  track(diag, "is_enabled"),
  track(require("bufferline.ui"), "element"),
  track(require("bufferline.segments"), "append"),
}
collectgarbage("collect")
collectgarbage("stop")
local before = collectgarbage("count")
local raw = nvim_bufferline()
local growth = collectgarbage("count") - before
collectgarbage("restart")
for _, reset in ipairs(restore) do
  reset()
end
assert(raw == last and #raw > 0)
local closures = 0
for _, item in ipairs(state.components) do
  if rawget(item, "component") then closures = closures + 1 end
end
-- Compare the live heap with and without the published render lists.
-- Do this last since it deliberately clears navigation state.
collectgarbage("collect")
local live = collectgarbage("count")
local visible = #state.visible_components
state.reset_render()
collectgarbage("collect")
local retained = live - collectgarbage("count")

io.write(
  vim.json.encode({
    mode = mode,
    phases_ms = phases,
    scenario = scenario,
    buffers = size,
    owners = vim.tbl_count(owners),
    samples = #draws,
    redraw = stats(draws),
    with_operation = stats(totals),
    samples_ms = draws,
    operation_samples_ms = totals,
    calls = calls,
    visible = visible,
    render_closures = closures,
    allocated_kib = growth,
    released_kib = retained,
    sha256 = vim.fn.sha256(raw),
  }),
  "\n"
)
