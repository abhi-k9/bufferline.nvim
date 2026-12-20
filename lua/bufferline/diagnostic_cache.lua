-- Exact namespace summaries adapted from abhi-k9/nvim-config's diagnostic cache.
-- Cache counts by (buffer, namespace) so enabling one source can change the
-- total without reading all its diagnostics again.
local M = {}
local attachment
local levels = require("bufferline.constants").diagnostic_levels
local missing = {
  __index = function() return { count = 0 } end,
}

local function count_by_namespace(diagnostics)
  local buffers = {}
  for _, diagnostic in ipairs(diagnostics) do
    local groups = buffers[diagnostic.bufnr] or {}
    buffers[diagnostic.bufnr] = groups
    local summary = groups[diagnostic.namespace] or { count = 0, severity = 5, errors = {} }
    groups[diagnostic.namespace] = summary
    summary.count = summary.count + 1
    summary.severity = math.min(summary.severity, diagnostic.severity)
    local level = levels[diagnostic.severity] or "other"
    summary.errors[level] = (summary.errors[level] or 0) + 1
  end
  return buffers
end

local function summarize(counts)
  local item = { count = 0, severity = 5, errors = {} }
  for severity, count in pairs(counts) do
    item.count = item.count + count
    item.severity = math.min(item.severity, severity)
    local key = levels[severity] or "other"
    item.errors[key] = (item.errors[key] or 0) + count
  end
  return item
end

local function count_pairs(buffers, total)
  -- Namespace metadata may include provider-specific user data. Fall
  -- back to the record scan if Neovim cannot copy the metadata.
  local ok, namespaces = pcall(vim.diagnostic.get_namespaces)
  if not ok or #buffers * vim.tbl_count(namespaces) * 8 > total then return end

  local result, seen = {}, 0
  for namespace in pairs(namespaces) do
    local opts = { namespace = namespace }
    for _, buf in ipairs(buffers) do
      -- A filter may have wiped a candidate since collection.
      if vim.api.nvim_buf_is_valid(buf) then
        local counts = vim.diagnostic.count(buf, opts)
        if next(counts) then
          local item = summarize(counts)
          seen = seen + item.count
          result[buf] = result[buf] or {}
          result[buf][namespace] = item
        end
      end
    end
  end
  -- Pairs are disjoint. If a new buffer or namespace was missing from
  -- the inventory, the unfiltered counts cannot cover the workspace.
  if seen == total then return result end
end

-- get() deep-copies every diagnostic, including messages and LSP data.
-- count() walks the same public store without copying the records. Only
-- probe the full buffer/source grid for large batches averaging at least
-- eight records per possible pair. Both algorithms count every severity.
local function workspace_counts(buffers)
  local total = 0
  for _, count in pairs(vim.diagnostic.count()) do
    total = total + count
  end
  if total == 0 then return {} end
  if total >= 4096 then
    local counts = count_pairs(buffers or vim.api.nvim_list_bufs(), total)
    if counts then return counts end
  end
  return count_by_namespace(vim.diagnostic.get())
end

-- Neovim does not emit DiagnosticChanged for enable/disable. Check once
-- per namespace and rebuild only the summaries whose inputs changed.
local function combine(groups)
  local summary = { count = 0, errors = {} }
  local severity = 5
  for _, item in pairs(groups) do
    if item.enabled then
      summary.count = summary.count + item.count
      severity = math.min(severity, item.severity)
      for level, count in pairs(item.errors) do
        summary.errors[level] = (summary.errors[level] or 0) + count
      end
    end
  end
  if summary.count == 0 then return end
  summary.level = levels[severity]
  return summary
end

local function update(counts, previous, removed)
  local result
  if removed and next(removed) then
    result = vim.tbl_extend("force", {}, previous)
    for id in pairs(removed) do
      result[id], removed[id] = nil, nil
    end
  end
  local filter = {}
  for bufnr, groups in pairs(counts) do
    filter.bufnr = bufnr
    local changed = false
    for namespace, summary in pairs(groups) do
      filter.ns_id = namespace
      local enabled = vim.diagnostic.is_enabled(filter)
      if summary.enabled ~= enabled then changed = true end
      summary.enabled = enabled
    end
    if changed then
      -- Keep the previous insert-mode snapshot intact.
      result = result or vim.tbl_extend("force", {}, previous)
      result[bufnr] = combine(groups)
    end
  end
  return result and setmetatable(result, missing) or previous
end

-- The uncached provider uses the same exact counts without attaching any
-- listeners or retaining the namespace index between reads.
function M.scan(buffers) return update(workspace_counts(buffers), setmetatable({}, missing)) end

function M.reset()
  if attachment then vim.api.nvim_del_augroup_by_id(attachment.group) end
  attachment = nil
end

local function attach()
  -- The first read seeds every buffer. Events mark individual buffers dirty,
  -- and the next read refreshes them and rebuilds the combined result as needed.
  local counts
  local result = setmetatable({}, missing)
  local dirty, removed = {}, {}
  local group = vim.api.nvim_create_augroup("BufferlineDiagnosticCache", { clear = true })
  vim.api.nvim_create_autocmd("DiagnosticChanged", {
    group = group,
    callback = function(args)
      if counts then dirty[args.buf] = true end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(args)
      if counts then counts[args.buf] = nil end
      dirty[args.buf] = nil
      removed[args.buf] = true
    end,
  })

  local function get(buffers)
    if not counts then counts = workspace_counts(buffers) end
    for bufnr in pairs(dirty) do
      counts[bufnr] = vim.api.nvim_buf_is_valid(bufnr) and count_by_namespace(vim.diagnostic.get(bufnr))[bufnr] or nil
      if not counts[bufnr] then removed[bufnr] = true end
      dirty[bufnr] = nil
    end
    result = update(counts, result, removed)
    return result
  end

  attachment = { get = get, group = group }
end

-- A blanket "all" can have exceptions. Even in that case a live read is
-- safe. Avoid relying on an OptionSet event while OptionSet itself is muted.
function M.events_ignored(value)
  if value == "" then return false end
  for event in value:lower():gmatch("[^,]+") do
    if event == "all" or event == "diagnosticchanged" or event == "bufwipeout" then return true end
  end
  return false
end

function M.get(buffers)
  if M.events_ignored(vim.o.eventignore) then
    M.reset()
    return M.scan(buffers)
  end
  if not attachment then attach() end
  return attachment.get(buffers)
end

return M
