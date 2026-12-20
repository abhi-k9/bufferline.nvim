local M = {}
---------------------------------------------------------------------------//
-- Constants
---------------------------------------------------------------------------//
M.padding = " "

M.indicator = "▎"

M.sep_names = {
  thin = "thin",
  thick = "thick",
  slant = "slant",
  slope = "slope",
  padded_slant = "padded_slant",
  padded_slope = "padded_slope",
}

---@type table<string, string[]>
M.sep_chars = {
  [M.sep_names.thin] = { "▏", "▕" },
  [M.sep_names.thick] = { "▌", "▐" },
  [M.sep_names.slant] = { "", "" },
  [M.sep_names.slope] = { "", "" },
  [M.sep_names.padded_slant] = { "" .. M.padding, "" .. M.padding },
  [M.sep_names.padded_slope] = { "" .. M.padding, "" .. M.padding },
}

-- With 'sessionoptions' including "globals", Neovim saves this mixed-case
-- global in the session file. Its spelling is part of the saved format.
M.positions_key = "BufferlinePositions"

M.visibility = {
  SELECTED = 3,
  INACTIVE = 2,
  NONE = 1,
}

M.diagnostic_levels = { "error", "warning", "info", "hint", "other" }

M.FOLDER_ICON = ""

M.ELLIPSIS = "…"

return M
