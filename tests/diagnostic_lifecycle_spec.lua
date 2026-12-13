local api, diag = vim.api, vim.diagnostic
local line = require("bufferline")
local state = require("bufferline.state")
local ns = api.nvim_create_namespace("bufferline-lifecycle")
local extra = api.nvim_create_namespace("bufferline-lifecycle-extra")

local function publish(source, buf, count, severity)
  local items = {}
  for i = 1, count do
    items[i] = { lnum = 0, col = 0, severity = severity, message = tostring(i) }
  end
  diag.set(source, buf, items)
end

local function setup(cache)
  line.setup({
    options = {
      diagnostics = "nvim_lsp",
      diagnostics_cache = cache,
      show_buffer_icons = false,
      persist_buffer_sort = false,
      diagnostics_indicator = function(n, level) return level .. n end,
    },
  })
end

describe("diagnostic redraw lifecycle", function()
  before_each(function() diag.config({ signs = false, underline = false, virtual_text = false }) end)

  after_each(function()
    diag.enable(true)
    diag.enable(true, { ns_id = extra })
    diag.reset(ns)
    diag.reset(extra)
    vim.cmd("silent! %bwipeout!")
    line.setup({})
  end)

  it("reconciles diagnostics after session loaders suppress change events", function()
    local id = api.nvim_get_current_buf()
    setup(true)
    publish(ns, id, 2, 1)
    assert.is_truthy(nvim_bufferline():find("error2", 1, true))
    api.nvim_exec_autocmds("SessionLoadPre", {})
    -- A session can reuse a buffer ID and its producers can change under
    -- eventignore. No subsequent DiagnosticChanged is guaranteed.
    local ignored = vim.o.eventignore
    vim.o.eventignore = "DiagnosticChanged"
    local ok, err = pcall(publish, ns, id, 3, 2)
    vim.o.eventignore = ignored
    assert(ok, err)
    api.nvim_exec_autocmds("SessionLoadPost", {})
    assert.is_truthy(nvim_bufferline():find("warning3", 1, true))
  end)
end)
