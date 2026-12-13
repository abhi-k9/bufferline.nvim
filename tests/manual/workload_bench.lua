-- nvim --headless -u NONE -i NONE -l tests/manual/workload_bench.lua <checkout> <scenario> [dependency]
-- Use the same working directory, editor and dependencies for both revisions.
local root, scenario, dependency = assert(arg[1]), assert(arg[2]), arg[3]
vim.opt.rtp:prepend(root)
vim.o.columns, vim.o.swapfile, vim.o.hidden = 120, false, true
local api = vim.api
local function create(count, prefix)
  local ids = { api.nvim_get_current_buf() }
  for i = 1, count do
    local id = ids[i] or api.nvim_create_buf(true, false)
    ids[i] = id
    api.nvim_buf_set_name(id, ("%s/file-%03d.py"):format(prefix, i))
  end
  return ids
end

if scenario == "scope" then
  vim.opt.rtp:prepend(assert(dependency, "pass a scope.nvim checkout"))
  require("scope").setup({})
end

local line = require("bufferline")
local options = { show_buffer_icons = false, always_show_bufferline = false }
local grouped = scenario == "groups"
local ids = create(grouped and 500 or 100, "a")
api.nvim_set_current_buf(ids[50])
local action
local clients = {}
local owners
if scenario == "switch" then
  action = function(i) api.nvim_set_current_buf(ids[i % 2 == 0 and 1 or 100]) end
elseif scenario == "tabs" or scenario == "scope" then
  vim.cmd.tabnew()
  local second = create(100, "b")
  api.nvim_set_current_buf(second[50])
  local tabs = api.nvim_list_tabpages()
  action = function(i) api.nvim_set_current_tabpage(tabs[i % 2 + 1]) end
elseif grouped then
  options.sort_by = "directory"
  options.custom_filter = function(id) return id % 3 ~= 0 end
  options.groups = { items = {
    { name = "even", matcher = function(buf) return buf.id % 2 == 0 end },
  } }
  action = function() end
elseif scenario == "resize" then
  local widths = { 32, 48, 80, 120, 180 }
  options.compact = true
  action = function(i) vim.o.columns = widths[i % #widths + 1] end
elseif scenario == "colors" then
  action = function(i) vim.cmd.colorscheme(i % 2 == 0 and "default" or "habamax") end
elseif scenario == "lsp" then
  local server = assert(dependency, "pass the pyright-langserver executable")
  options.diagnostics, options.diagnostics_cache = "nvim_lsp", true
  vim.bo.filetype = "python"
  for i = 1, 2 do
    clients[i] = assert(vim.lsp.start({
      name = "bufferline-probe-" .. i,
      cmd = { server, "--stdio" },
      root_dir = vim.fn.getcwd(),
    }))
  end
  assert(
    vim.wait(10000, function()
      for _, id in ipairs(clients) do
        local client = vim.lsp.get_client_by_id(id)
        if not (client and client.initialized and vim.lsp.buf_is_attached(ids[50], id)) then return false end
      end
      return true
    end, 20),
    "LSP clients failed to attach"
  )
  action = function() end
elseif scenario == "live" or scenario == "cached" then
  options.diagnostics, options.diagnostics_cache = "nvim_lsp", scenario == "cached"
  local ns = api.nvim_create_namespace("workload")
  vim.diagnostic.config({ virtual_text = false, signs = false, underline = false })
  local function batch(severity)
    local items = {}
    for n = 1, 100 do
      items[n] = { lnum = 0, col = 0, message = "probe", severity = severity or (n % 4 + 1) }
    end
    return items
  end
  -- Neovim annotates each diagnostic in place. Never share objects between
  -- buffers, including when replacing one batch during the timing loop.
  for _, id in ipairs(ids) do
    vim.diagnostic.set(ns, id, batch())
  end
  local all = vim.diagnostic.get(nil, { namespace = ns })
  owners = {}
  for _, d in ipairs(all) do
    owners[d.bufnr] = (owners[d.bufnr] or 0) + 1
  end
  assert(#all == 10000 and vim.tbl_count(owners) == 100)
  for _, id in ipairs(ids) do
    assert(owners[id] == 100)
  end
  local batches = {}
  for i = 1, 80 do
    batches[i] = batch(i % 4 + 1)
  end
  action = function(i) vim.diagnostic.set(ns, ids[i], batches[i]) end
else
  error("unknown scenario " .. scenario)
end
line.setup({ options = options })
if grouped then
  for i = 1, 20 do
    line.groups.add_element("pinned", { id = ids[i] })
  end
end
local samples = {}
for i = 1, 80 do
  local start = vim.uv.hrtime()
  action(i)
  local raw = nvim_bufferline()
  local elapsed = (vim.uv.hrtime() - start) / 1e6
  assert(#raw > 0)
  if i > 20 then samples[#samples + 1] = elapsed end
  if scenario == "scope" then assert(#line.get_elements().elements == 100) end
  if owners then
    local summary = require("bufferline.state").components[i].diagnostics
    assert(summary.count == 100 and summary.errors[({ "error", "warning", "info", "hint" })[i % 4 + 1]] == 100)
  end
end
if #clients > 0 then
  assert(#vim.lsp.get_clients({ bufnr = ids[50] }) == 2)
  for _, id in ipairs(clients) do
    vim.lsp.get_client_by_id(id):stop()
  end
end
table.sort(samples)
io.write(
  vim.json.encode({
    scenario = scenario,
    median_ms = (samples[30] + samples[31]) / 2,
    p95_ms = samples[57],
    samples = #samples,
    listed = #line.get_elements().elements,
    diagnostic_buffers = owners and vim.tbl_count(owners),
    clients = #clients,
  }),
  "\n"
)
