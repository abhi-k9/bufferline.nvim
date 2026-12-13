-- Use -l so OptionSet fires after startup. This probe needs no test plugins.
vim.opt.runtimepath:prepend(assert(arg[1]))
local diag = vim.diagnostic
local ns = vim.api.nvim_create_namespace("bufferline-event-probe")
local line = require("bufferline")
local state = require("bufferline.state")
line.setup({ options = { diagnostics = "nvim_lsp", diagnostics_cache = true, show_buffer_icons = false } })

local function publish(level) diag.set(ns, 0, { { lnum = 0, col = 0, severity = level, message = "change" } }) end

local function check(level)
  nvim_bufferline()
  local summary = state.components[1].diagnostics
  assert(summary.level == level, ("expected %s, got %s"):format(level, summary.level))
end

publish(1)
check("error")
vim.o.eventignore = "WinEnter,DiagnosticChanged"
publish(2)
check("warning")
publish(3)
check("info")
vim.o.eventignore = ""
check("info")

-- A same-size replacement entirely between frames has no DiagnosticChanged
-- and no intermediate redraw to tell the cache it missed an update.
vim.o.eventignore = "all"
publish(4)
vim.o.eventignore = ""
check("hint")
diag.reset(ns)
check(nil)
