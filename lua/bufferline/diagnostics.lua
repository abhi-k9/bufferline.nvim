local lazy = require("bufferline.lazy")
local config = lazy.require("bufferline.config") ---@module "bufferline.config"
local ui = lazy.require("bufferline.ui") ---@module "bufferline.ui"
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"

local M = {}

local fn = vim.fn

local severity_name = utils.tbl_add_reverse_lookup(require("bufferline.constants").diagnostic_levels)
local mt = {
  __index = function() return { count = 0 } end,
}

-- Insert mode can freeze the last published summary. Keep one per provider so
-- a switch between Neovim and CoC cannot reuse the other source's counts.
local last_diagnostics_result = {}
local coc_request_id = 0
local coc_diagnostics = setmetatable({}, mt)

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
  coc_diagnostics = setmetatable({}, mt)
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

local function is_disabled(diagnostics)
  if diagnostics == "coc" then return vim.g.coc_service_initialized ~= 1 end
  return diagnostics ~= "nvim_lsp"
end

local function is_insert() -- insert or replace
  local mode = vim.api.nvim_get_mode().mode
  return mode == "i" or mode == "ic" or mode == "ix" or mode == "R" or mode == "Rc" or mode == "Rx"
end

-- A CoC reply is a complete snapshot. Aggregate once at publication so a
-- redraw never walks the diagnostic list or mutates a frozen insert snapshot.
local function summarize_coc(records)
  local result = setmetatable({}, mt)
  if type(records) ~= "table" or #records == 0 then return result end
  local names = utils.buffers_by_name()
  for _, record in ipairs(records) do
    local file = type(record) == "table" and record.file
    if type(file) == "string" and file ~= "" and not file:find("%z") and type(record.level) == "number" then
      -- CoC can also return relative paths. Resolve each distinct spelling once.
      if names[file] == nil then names[file] = names[fn.fnamemodify(file, ":p")] or false end
      local buf = names[file]
      if buf then
        local summary = rawget(result, buf)
        local level = severity_name[record.level] or "other"
        if not summary then
          summary = { count = 0, errors = {}, level = level }
          result[buf] = summary
        elseif severity_name[level] < severity_name[summary.level] then
          summary.level = level
        end
        summary.count = summary.count + 1
        summary.errors[level] = (summary.errors[level] or 0) + 1
      end
    end
  end
  return result
end

-- Only the latest request in the current setup may publish a reply. An older
-- reply can arrive after a newer one has already cleared the errors.
function M.refresh_coc_diagnostics()
  coc_request_id = coc_request_id + 1
  local id = coc_request_id
  pcall(fn.CocActionAsync, "diagnosticList", function(err, response)
    if id ~= coc_request_id or err ~= vim.NIL then return end
    coc_diagnostics = summarize_coc(response)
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
  last_diagnostics_result.coc = coc_diagnostics
  return coc_diagnostics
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
