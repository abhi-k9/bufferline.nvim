local lazy = require("bufferline.lazy")
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local ui = lazy.require("bufferline.ui") ---@module "bufferline.ui"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"

local M = {}

local fn = vim.fn

local severity_name = utils.tbl_add_reverse_lookup({
  [1] = "error",
  [2] = "warning",
  [3] = "info",
  [4] = "hint",
  [5] = "other",
})

setmetatable(severity_name, {
  __index = function() return "other" end,
})

-- Insert mode can freeze the last published summary. Keep one per provider so
-- a switch between Neovim and CoC cannot reuse the other source's counts.
local last_diagnostics_result = {}
local coc_request_id = 0
local coc_diagnostics = {}

-- Session loaders can suppress DiagnosticChanged while replacing diagnostics
-- on a surviving buffer. Drop the insert-mode snapshot as well as the index.
function M.reset_native()
  last_diagnostics_result.nvim_lsp = nil
  local cache = package.loaded["bufferline.diagnostic_cache"]
  if cache then cache.reset() end
end

function M.setup(provider)
  -- Pending CoC replies belong to the previous setup.
  coc_request_id = coc_request_id + 1
  last_diagnostics_result = {}
  coc_diagnostics = {}
  local group = vim.api.nvim_create_augroup("BufferlineCoC", { clear = true })
  if provider == "coc" then
    vim.api.nvim_create_autocmd("User", {
      group = group,
      pattern = "CocDiagnosticChange",
      callback = M.refresh_coc_diagnostics,
    })
  end
  M.reset_native()
end

local function get_err_dict(errs)
  local ds = {}
  local max = #severity_name
  for _, err in ipairs(errs) do
    if err then
      -- calculate max severity
      local sev_num = err.severity
      local sev_level = severity_name[sev_num]
      if sev_num < max then max = sev_num end
      -- increment diagnostics dict
      if ds[sev_level] then
        ds[sev_level] = ds[sev_level] + 1
      else
        ds[sev_level] = 1
      end
    end
  end
  local max_severity = severity_name[max]
  return { level = max_severity, errors = ds }
end

local mt = {
  __index = function(_, _) return { count = 0, level = nil } end,
}

local function is_disabled(diagnostics)
  if diagnostics == "coc" then return vim.g.coc_service_initialized ~= 1 end
  return diagnostics ~= "nvim_lsp"
end

local function is_insert() -- insert or replace
  local mode = vim.api.nvim_get_mode().mode
  return mode == "i" or mode == "ic" or mode == "ix" or mode == "R" or mode == "Rc" or mode == "Rx"
end

-- Only the latest request in the current setup may publish a reply. An older
-- reply can arrive after a newer one has already cleared the errors.
function M.refresh_coc_diagnostics()
  coc_request_id = coc_request_id + 1
  local id = coc_request_id
  pcall(fn.CocActionAsync, "diagnosticList", function(err, response)
    if id ~= coc_request_id or err ~= vim.NIL then return end
    local result, by_name = {}, {}
    for _, diagnostic in ipairs(type(response) == "table" and response or {}) do
      local name = diagnostic.file
      local bufnr = by_name[name] or fn.bufnr(name)
      by_name[name] = bufnr
      if bufnr ~= -1 then
        result[bufnr] = result[bufnr] or {}
        table.insert(result[bufnr], { severity = diagnostic.level })
      end
    end
    coc_diagnostics = result
    ui.refresh()
  end)
end

function M.combine(diagnostics)
  if #diagnostics < 1 then return {} end
  local result = {
    sev_code = severity_name[diagnostics[1].level],
    errors = {},
    count = 0,
  }
  for _, diag in pairs(diagnostics) do
    result.sev_code = math.min(result.sev_code, severity_name[diag.level])
    for severity, count in pairs(diag.errors) do
      result.errors[severity] = count + (result.errors[severity] or 0)
      result.count = count + result.count
    end
  end
  return {
    level = severity_name[result.sev_code],
    errors = result.errors,
    count = result.count,
  }
end

---@param opts table
---@param buffers? integer[] All buffer IDs from the current frame, including unlisted buffers
function M.get(opts, buffers)
  if is_disabled(opts.diagnostics) then return setmetatable({}, mt) end
  local native = opts.diagnostics == "nvim_lsp"
  if is_insert() then
    local update = (native and vim.diagnostic.config().update_in_insert)
      or (not native and opts.diagnostics_update_in_insert)
    if not update then return last_diagnostics_result[opts.diagnostics] or setmetatable({}, mt) end
  end
  if native then
    local cache = require("bufferline.diagnostic_cache")
    local result = opts.diagnostics_cache and cache.get(buffers) or cache.scan(buffers)
    last_diagnostics_result.nvim_lsp = result
    return result
  end
  local result = {}
  for buf_num, items in pairs(coc_diagnostics) do
    local d = get_err_dict(items)
    result[buf_num] = {
      count = #items,
      level = d.level,
      errors = d.errors,
    }
  end
  last_diagnostics_result[opts.diagnostics] = result
  return setmetatable(result, mt)
end

---@param context bufferline.RenderContext
---@return string? Empty text still carries severity to the filename.
function M.label(context)
  local opts = context.options or config.options
  if is_disabled(opts.diagnostics) then return end

  local user_indicator = opts.diagnostics_indicator
  local element = context.tab
  local diagnostics = element.diagnostics
  if not diagnostics or not diagnostics.count or diagnostics.count < 1 then return end

  -- By default, even an empty indicator carries severity to the label.
  local indicator = ""
  if type(user_indicator) == "function" then
    local ctx = { buffer = element, tab = element }
    indicator = user_indicator(diagnostics.count, diagnostics.level, diagnostics.errors, ctx) or ""
  end

  if indicator == "" and opts.diagnostics_highlight_name == false then return end
  return indicator
end

-- Layout needs only the formatted text. Build highlight extensions only
-- for entries that fit, without running a user indicator a second time.
---@param context bufferline.RenderContext
---@param indicator? string
---@return bufferline.Segment?
function M.component(context, indicator)
  if indicator == nil then indicator = M.label(context) end
  if indicator == nil then return end
  local opts = context.options or config.options
  local highlights = context.current_highlights
  local diagnostics = context.tab.diagnostics
  local diag_highlight = highlights[diagnostics.level .. "_diagnostic"] or highlights.diagnostic or ""
  if opts.diagnostics_highlight_name == false then return { text = indicator, highlight = diag_highlight } end
  local highlight = highlights[diagnostics.level] or ""
  return {
    text = indicator,
    highlight = diag_highlight,
    attr = {
      extends = {
        { id = ui.components.id.name, highlight = highlight },
        { id = ui.components.id.groups, highlight = highlight },
      },
    },
  }
end

return M
