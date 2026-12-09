-- nvim --headless -u NONE -i NONE -l tests/manual/redraw_bench.lua <checkout> <total> <listed> distinct|repeated [raw-output]
-- Run from the same working directory when comparing checkouts.
local root, total, listed, naming = arg[1], tonumber(arg[2]), tonumber(arg[3]), arg[4]
assert(root and listed and total and listed >= 1 and total >= listed)
assert(naming == "distinct" or naming == "repeated")
vim.opt.rtp:prepend(root)
vim.o.columns = 120
vim.o.swapfile = false
local api = vim.api
local shown, next_listed = 0, 1
local active
-- Space listed buffers across the entire ID range and focus the middle one
-- so width clipping exercises both sides of the active entry.
for i = 1, total do
  local is_listed = i == next_listed
  local id = i == 1 and api.nvim_get_current_buf() or api.nvim_create_buf(is_listed, false)
  local filename = naming == "repeated" and "init.lua" or ("file-%03d.lua"):format(i)
  api.nvim_buf_set_name(id, ("module-%03d/%s"):format(i, filename))
  if is_listed then
    shown = shown + 1
    next_listed = 1 + math.floor(shown * total / listed)
    if shown == math.ceil(listed / 2) then active = id end
  end
end
assert(#api.nvim_list_bufs() == total and #vim.fn.getbufinfo({ buflisted = 1 }) == listed)
api.nvim_set_current_buf(active)
require("bufferline").setup({
  options = {
    always_show_bufferline = false,
    show_buffer_icons = false,
    numbers = function(opts) return tostring(opts.jump_position) end,
  },
})
-- Keep setup and warm-up outside the timed region. Each sample covers the
-- complete tabline expression, including clipping and string formatting.
for _ = 1, 20 do
  nvim_bufferline()
end
local samples, rendered = {}, nil
for i = 1, 60 do
  local start = vim.uv.hrtime()
  rendered = nvim_bufferline()
  samples[i] = (vim.uv.hrtime() - start) / 1e6
end
if arg[5] then
  local file = assert(io.open(arg[5], "wb"))
  file:write(rendered)
  file:close()
end
io.write(vim.json.encode({ samples_ms = samples, sha256 = vim.fn.sha256(rendered) }), "\n")
