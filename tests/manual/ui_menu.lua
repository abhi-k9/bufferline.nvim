-- Lazy is deliberately absent from the embedded editor. Install just the
-- public keyboard shortcut from the supplied spec and send the real keys.
-- A right-click follows a different route through Neovim's tabline, so it
-- must never stand in for a missing keyboard mapping.
local M = {}
local api = vim.api

function M.keyboard(spec)
  local lhs = "<leader>bm"
  for _, key in ipairs(spec.keys or {}) do
    if type(key) == "table" and key[1] == lhs then
      local mode = key.mode or "n"
      if mode == "n" or (type(mode) == "table" and vim.tbl_contains(mode, "n")) then
        local rhs = key[2]
        assert(type(rhs) == "function" or type(rhs) == "string", lhs .. " has no action")
        vim.keymap.set("n", lhs, rhs, { silent = true })
        -- Mapping errors can otherwise leave a partially opened float and
        -- a hit-enter prompt that looks like an RPC timeout to the runner.
        vim.v.errmsg = ""
        api.nvim_feedkeys(vim.keycode(lhs), "mx", false)
        assert(vim.v.errmsg == "", vim.v.errmsg)
        return
      end
    end
  end
  error("Bufferline spec is missing its normal-mode " .. lhs .. " menu mapping")
end

-- Checking only for a float would also accept an unrelated popup, or a
-- menu opened for the active buffer instead of the right-clicked buffer.
function M.dismiss(target)
  local win = api.nvim_get_current_win()
  local menu = api.nvim_win_get_config(win)
  assert(menu.relative == "editor", "buffer menu did not open")
  local title = ""
  for _, part in ipairs(menu.title or {}) do
    title = title .. part[1]
  end
  local name = vim.fn.fnamemodify(api.nvim_buf_get_name(target), ":t")
  assert(title:find(name, 1, true), ("expected menu for %s, got %s"):format(name, title))
  assert(vim.fn.maparg("q", "n", false, true).buffer == 1, "menu has no local q mapping")
  api.nvim_feedkeys("q", "mx", false)
  assert(not api.nvim_win_is_valid(win), "q did not dismiss the buffer menu")
end

return M
