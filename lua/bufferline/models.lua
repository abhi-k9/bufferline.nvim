local lazy = require("bufferline.lazy")
local utils = lazy.require("bufferline.utils") ---@module "bufferline.utils"
local duplicates = lazy.require("bufferline.duplicates") ---@module "bufferline.duplicates"
local log = lazy.require("bufferline.utils.log") ---@module "bufferline.utils.log"
local constants = lazy.require("bufferline.constants") ---@module "bufferline.constants"

local M = {}

local api = vim.api
local fn = vim.fn
local fmt = string.format
local visibility = constants.visibility

-- Buffers, tabpages and group markers share the Component interface used by
-- ui.tabline(). Layout reads length in screen cells. Once it knows which
-- neighbors fit, it calls component(next_item) to obtain the styled segments.

--- The base class that represents a visual tab in the tabline
--- i.e. not necessarily representative of a vim tab or buffer
---@class bufferline.Component
local Component = {}

---@param field string
local function not_implemented(field)
  log.debug(debug.traceback("Stack trace:"))
  error(fmt("%s is not implemented yet", field))
end

---@generic T
---@param t table
---@return T
function Component:new(t)
  assert(t.type, "all components must have a type")
  -- Defaults belong to this subclass. A later constructor must not change
  -- whether existing group markers can receive focus.
  t.length = t.length or 0
  if t.focusable == nil then t.focusable = true end
  t.component = t.component or function() not_implemented("component") end
  setmetatable(t, self)
  self.__index = self
  return t
end

-- Group markers override this with false. Focusable subclasses query Neovim.
function Component:current() not_implemented("current") end

---Determine if the current view tab should be treated as the end of a section
---@return boolean
function Component:is_end() return self.type:match("group") end

---@return bufferline.TabElement?
function Component:as_element()
  ---@diagnostic disable-next-line: return-type-mismatch
  if self.type == "buffer" or self.type == "tab" then return self end
end

---Find the directory prefix of an element up to a certain depth
---@param depth integer
---@param formatter (fun(path: string, depth: integer): string)?
---@return string
function Component:__ancestor(depth, formatter)
  if self.type ~= "buffer" and self.type ~= "tab" then return "" end
  local dir = duplicates.ancestor(self.path, depth)
  if formatter then dir = formatter(dir, depth) end
  return dir
end

local GroupView = Component:new({ type = "group", focusable = false })

function GroupView:new(group)
  assert(group, "The type should be passed to a group on create")
  assert(group.component, "a group MUST have a component")
  setmetatable(group, self)
  self.__index = self
  return group
end

function GroupView:current() return false end

---@type bufferline.Tab
local Tabpage = Component:new({ type = "tab" })

local function get_modified_state(buffers)
  for _, buf in pairs(buffers) do
    if vim.bo[buf].modified then return true end
  end
  return false
end

function Tabpage:new(tab)
  tab.name = tab.name or fn.fnamemodify(tab.path, ":t")
  assert(tab.buf, "A tab must have a representative buffer")
  tab.modifiable = vim.bo[tab.buf].modifiable
  tab.modified = get_modified_state(tab.buffers)
  tab.buftype = vim.bo[tab.buf].buftype
  tab.extension = fn.fnamemodify(tab.path, ":e")
  tab.icon, tab.icon_highlight = utils.get_icon({
    filetype = vim.bo[tab.buf].filetype,
    directory = fn.isdirectory(tab.path) > 0,
    path = tab.path,
    extension = tab.extension,
    type = tab.buftype,
  })
  if tab.name_formatter and type(tab.name_formatter) == "function" then
    tab.name = tab.name_formatter({
      name = tab.name,
      path = tab.path,
      bufnr = tab.buf,
      tabnr = tab.id,
      buffers = tab.buffers,
    }) or tab.name
  end
  setmetatable(tab, self)
  self.__index = self
  return tab
end

--- @return bufferline.Visibility
function Tabpage:visibility(frame)
  if frame then return frame.current == self.id and visibility.SELECTED or visibility.NONE end
  if self:current() then return visibility.SELECTED end
  if self:visible() then return visibility.INACTIVE end
  return visibility.NONE
end

function Tabpage:current() return api.nvim_get_current_tabpage() == self.id end

--- NOTE: A visible tab page is the current tab page
function Tabpage:visible() return api.nvim_get_current_tabpage() == self.id end

--- @param depth number
--- @param formatter fun(path: string, depth: integer): string
--- @return string
function Tabpage:ancestor(depth, formatter)
  if self.duplicated == "element" then return "(duplicated) " end
  return self:__ancestor(depth, formatter)
end

---@alias BufferComponent fun(next_item: bufferline.Component?): bufferline.Segment[]

---@type bufferline.Buffer
local Buffer = Component:new({ type = "buffer" })

-- Avoid two Vimscript calls per buffer for POSIX paths. A leading dot
-- alone does not introduce an extension. Keep Neovim's native handling of
-- drive letters, mixed separators and shellslash on Windows.
local windows = fn.has("win32") == 1
local function filename_parts(path)
  if windows then return fn.fnamemodify(path, ":t"), fn.fnamemodify(path, ":e") end
  local name = path:match("^.*/(.*)$") or path
  return name, name:match("^.+%.(.*)$") or ""
end

---create a new buffer class
---@param buf bufferline.Buffer
---@return bufferline.Buffer
function Buffer:new(buf, options)
  assert(buf, "A buffer must be passed to create a buffer class")
  options = options or require("bufferline.config").options
  local target = { buf = buf.id }
  buf.modifiable = api.nvim_get_option_value("modifiable", target)
  buf.modified = api.nvim_get_option_value("modified", target)
  buf.buftype = api.nvim_get_option_value("buftype", target)
  local filename, extension = filename_parts(buf.path)
  buf.extension = extension
  local is_directory = buf.path ~= "" and fn.isdirectory(buf.path) > 0
  buf.icon, buf.icon_highlight = "", ""
  if options.show_buffer_icons or options.get_element_icon then
    buf.icon, buf.icon_highlight = utils.get_icon({
      filetype = options.get_element_icon and api.nvim_get_option_value("filetype", target) or nil,
      filename = not options.get_element_icon and filename or nil,
      directory = is_directory,
      path = buf.path,
      extension = buf.extension,
      type = buf.buftype,
    })
  end
  local name = "[No Name]"
  if buf.path and #buf.path > 0 then
    name = filename
    name = is_directory and name .. "/" or name
  end

  if buf.name_formatter and type(buf.name_formatter) == "function" then
    name = buf.name_formatter({ name = name, path = buf.path, bufnr = buf.id }) or name
  end

  buf.name = name

  setmetatable(buf, self)
  self.__index = self
  return buf
end

---@return bufferline.Visibility
function Buffer:visibility(frame)
  if frame then
    if frame.current == self.id then return visibility.SELECTED end
    return frame.visible[self.id] and visibility.INACTIVE or visibility.NONE
  end
  if self:current() then return visibility.SELECTED end
  if self:visible() then return visibility.INACTIVE end
  return visibility.NONE
end

function Buffer:current() return api.nvim_get_current_buf() == self.id end

function Buffer:visible() return fn.bufwinnr(self.id) > 0 end

--- @param depth integer
--- @param formatter fun(path: string, depth: integer): string
--- @return string
function Buffer:ancestor(depth, formatter) return self:__ancestor(depth, formatter) end

M.Buffer = Buffer
M.Tabpage = Tabpage
M.GroupView = GroupView

return M
