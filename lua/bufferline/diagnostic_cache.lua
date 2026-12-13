-- Exact namespace summaries adapted from abhi-k9/nvim-config's diagnostic cache.
-- Cache counts by (buffer, namespace) so enabling one source can change the
-- total without reading all its diagnostics again.
local M = {}
local attachment
local levels = { "error", "warning", "info", "hint", "other" }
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
  for bufnr, groups in pairs(counts) do
    local changed = false
    for namespace, summary in pairs(groups) do
      local enabled = vim.diagnostic.is_enabled({ bufnr = bufnr, ns_id = namespace })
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
function M.scan() return update(count_by_namespace(vim.diagnostic.get()), setmetatable({}, missing)) end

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

  local function get()
    if not counts then counts = count_by_namespace(vim.diagnostic.get()) end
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

function M.get()
  if not attachment then attach() end
  return attachment.get()
end

return M
