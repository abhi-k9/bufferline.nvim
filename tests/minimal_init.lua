local M = {}

function M.root(root)
  local f = debug.getinfo(1, "S").source:sub(2)
  return vim.fn.fnamemodify(f, ":p:h:h") .. "/" .. (root or "")
end

---@param plugin string
function M.load(plugin)
  local name = plugin:match(".*/(.*)")
  local package_root = M.root(".tests/site/pack/deps/start/")
  assert(vim.uv.fs_stat(package_root .. name), "Run bash scripts/bootstrap-tests.sh first: missing " .. plugin)
end

function M.setup()
  -- Plenary uses this init in its child processes too. Limit plugin discovery
  -- to this checkout, Neovim's runtime and the bootstrapped test packages.
  vim.cmd([[set runtimepath=$VIMRUNTIME]])
  -- Release archives keep the bundled vimdoc parser outside $VIMRUNTIME.
  -- The help example sets filetype=help, which loads that parser on 0.13.
  local lib = vim.fs.normalize(vim.env.VIMRUNTIME .. "/../../../lib/nvim")
  if vim.uv.fs_stat(lib) then vim.opt.runtimepath:append(lib) end
  vim.opt.runtimepath:append(M.root())
  vim.opt.packpath = { M.root(".tests/site"), vim.env.VIMRUNTIME }
  M.load("nvim-lua/plenary.nvim")
  M.load("nvim-tree/nvim-web-devicons")
  vim.env.XDG_CONFIG_HOME = M.root(".tests/config")
  vim.env.XDG_DATA_HOME = M.root(".tests/data")
  vim.env.XDG_STATE_HOME = M.root(".tests/state")
  vim.env.XDG_CACHE_HOME = M.root(".tests/cache")
end

vim.o.swapfile = false
vim.o.shadafile = "NONE"
_G.__TEST = true -- Some modules expose private helpers for focused specs.

M.setup()
