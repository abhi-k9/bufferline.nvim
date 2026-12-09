local lazy = {}

--- Defer loading a table-valued module until a caller reads or writes a field.
--- Later accesses go through require's module cache. Mutations reach the same
--- exported table that a direct require would return.
---@param require_path string
---@return table
lazy.require = function(require_path)
  return setmetatable({}, {
    __index = function(_, key) return require(require_path)[key] end,
    __newindex = function(_, key, value) require(require_path)[key] = value end,
  })
end

return lazy
