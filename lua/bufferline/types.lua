---@meta _

-- Shared Lua language server annotations. Options take their runtime defaults
-- from config.lua and the entry constructors live in models.lua.

---@class bufferline.DebugOpts
---@field logging boolean

---@class bufferline.GroupOptions
---@field toggle_hidden_on_enter? boolean re-open hidden groups on bufenter

---@class bufferline.GroupOpts
---@field options? bufferline.GroupOptions
---@field items? bufferline.Group[]

---@class bufferline.Indicator
---@field style? "underline" | "icon" | "none"
---@field icon? string|string[]

---@alias bufferline.Mode 'tabs' | 'buffers'

---@alias bufferline.DiagnosticIndicator fun(count: number, level: string, errors: table<string, integer>, ctx: {buffer: bufferline.TabElement, tab: bufferline.TabElement}): string?

---@alias bufferline.HoverOptions {reveal?: string[], delay?: integer, enabled?: boolean}
---@alias bufferline.IconFetcherOpts {directory: boolean, filename: string?, path: string, extension: string, filetype: string?, type: string}
---@alias bufferline.Command string | fun(id: integer) | false
---@alias bufferline.CustomArea fun(): table[]

---@class bufferline.Options
---@field public mode? bufferline.Mode
---@field public style_preset? bufferline.StylePreset | bufferline.StylePreset[]
---@field public custom_areas? {left?: bufferline.CustomArea, right?: bufferline.CustomArea}
---@field public pick? {alphabet: string}
---@field public debug? bufferline.DebugOpts
---@field public numbers? 'none' | 'ordinal' | 'buffer_id' | 'both' | fun(opts: NumbersFuncOpts): string
---@field public buffer_close_icon? string
---@field public modified_icon? string
---@field public close_icon? string
---@field public open_buffer? fun(bufnr: integer)
---@field public close_command? bufferline.Command
---@field public custom_filter? fun(buf: number, bufnums: number[]): boolean
---@field public left_mouse_command? bufferline.Command
---@field public right_mouse_command? bufferline.Command
---@field public middle_mouse_command? bufferline.Command
---@field public indicator? bufferline.Indicator
---@field public clickable_trunc_markers? boolean
---@field public left_trunc_marker? string
---@field public right_trunc_marker? string
---@field public separator_style? string | {[1]: string, [2]: string}
---@field public name_formatter? fun(entry: {name: string, path: string, bufnr: integer, tabnr: integer?, buffers: integer[]?}): string?
---@field public tab_size? number
---@field public truncate_names? boolean
---@field public max_name_length? number
---@field public color_icons? boolean
---@field public show_buffer_icons? boolean
---@field public show_buffer_close_icons? boolean
---@field public get_element_icon? fun(opts: bufferline.IconFetcherOpts): string?, string?
---@field public show_close_icon? boolean
---@field public show_tab_indicators? boolean
---@field public show_duplicate_prefix? boolean
---@field public duplicates_across_groups? boolean
---@field public enforce_regular_tabs? boolean
---@field public compact? boolean
---@field public always_show_bufferline? boolean
---@field public auto_toggle_bufferline? boolean
---@field public persist_buffer_sort? boolean
---@field public tab_local_order? boolean
---@field public move_wraps_at_ends? boolean
---@field public max_prefix_length? number
---@field public sort_by? 'none' | 'insert_after_current' | 'insert_at_end' | 'id' | 'extension' | 'relative_directory' | 'directory' | 'tabs' | fun(buffer_a: bufferline.TabElement, buffer_b: bufferline.TabElement): boolean
---@field public diagnostics? false | 'nvim_lsp' | 'coc'
---@field public diagnostics_cache? boolean
---@field public diagnostics_highlight_name? boolean
---@field public diagnostics_indicator? bufferline.DiagnosticIndicator | false
---@field public diagnostics_update_in_insert? boolean
---@field public diagnostics_update_on_event? boolean
---@field public offsets? table[]
---@field public groups? bufferline.GroupOpts
---@field public themable? boolean
---@field public hover? bufferline.HoverOptions

---@class bufferline.HLLink
---@field attribute 'fg' | 'bg'
---@field highlight string

---@class bufferline.HLGroup
---@field fg? string | bufferline.HLLink
---@field bg? string | bufferline.HLLink
---@field sp? string
---@field ctermfg? integer
---@field ctermbg? integer
---@field default? boolean
---@field link? string
---@field bold? boolean
---@field italic? boolean
---@field underline? boolean
---@field undercurl? boolean
---@field hl_group? string

---@alias bufferline.Highlights table<string, bufferline.HLGroup>

---@class bufferline.UserConfig
---@field public options? bufferline.Options
---@field public highlights? bufferline.Highlights | fun(defaults: bufferline.Config): bufferline.Highlights

---@class bufferline.Config
---@field public options? bufferline.Options
---@field public highlights? bufferline.Highlights
---@field user bufferline.UserConfig original copy of user preferences
---@field merge fun(self: bufferline.Config, defaults: bufferline.Config): bufferline.Config
---@field validate fun(self: bufferline.Config, defaults: bufferline.Config, resolved: bufferline.Highlights): nil
---@field resolve fun(self: bufferline.Config, defaults: bufferline.Config): bufferline.Highlights?
---@field is_tabline fun(self: bufferline.Config):boolean
---@field is_bufferline fun(self: bufferline.Config):boolean

--- @alias bufferline.Visibility 1 | 2 | 3
--- @alias bufferline.Duplicate "path" | "element" | nil

---@class bufferline.Component
---@field name? string
---@field id integer
---@field path? string
---@field length integer
---@field component BufferComponent
---@field hidden boolean
---@field focusable boolean
---@field type 'group' | 'group_end' | 'group_start' | 'buffer' | 'tab'

---@generic T
---@alias bufferline.AncestorSearch fun(self: T, depth: integer, formatter: (fun(string, integer): string)?): string

---@alias bufferline.TabElement bufferline.Tab|bufferline.Buffer

---@class bufferline.Tab : bufferline.Component
---@field public diagnostics table
---@field public ordinal integer
---@field public buftype string
---@field public icon_highlight? string
---@field public prefix_count? integer
---@field public render_compact? fun(name: string, width: integer): bufferline.Segment[]
---@field public id integer Neovim tabpage handle
---@field public buf integer Representative buffer number used for this tab's label
---@field public buffers integer[] Buffers from the tab's windows, possibly repeated
---@field number_ordinal integer Original position used by ordinal labels
---@field jump_position integer? Position in the focusable list after sorting
---@field public icon string
---@field public name string
---@field public group? string
---@field public letter? string
---@field public modified boolean
---@field public modifiable boolean
---@field public duplicated bufferline.Duplicate
---@field public extension string the file extension
---@field public path string the full path to the file
---@field public visibility fun(self: bufferline.Tab, frame?: bufferline.Frame): integer
---@field public current fun(self: bufferline.Tab): boolean
---@field public visible fun(self: bufferline.Tab): boolean
---@field public ancestor bufferline.AncestorSearch
---@field public __ancestor bufferline.AncestorSearch

---@class bufferline.Buffer : bufferline.Component
---@field public extension string the file extension
---@field public path string the full path to the file
---@field public name_formatter function? dictates how the name should be shown
---@field public id integer the buffer number
---@field public name string the visible name for the file
---@field public icon string the icon
---@field public icon_highlight string?
---@field public diagnostics table
---@field public modified boolean
---@field public modifiable boolean
---@field public buftype string
---@field public letter string?
---@field number_ordinal integer Original ordinal for number labels, before sorting
---@field jump_position integer?
---@field public ordinal integer
---@field public duplicated bufferline.Duplicate
---@field public prefix_count? integer
---@field public component BufferComponent
---@field public render_compact? fun(name: string, width: integer): bufferline.Segment[]
---@field public group string?
---@field public length integer the length of the buffer component
---@field public visibility fun(self: bufferline.Buffer, frame?: bufferline.Frame): integer
---@field public current fun(self: bufferline.Buffer): boolean
---@field public visible fun(self: bufferline.Buffer): boolean
---@field public ancestor bufferline.AncestorSearch
---@field public __ancestor bufferline.AncestorSearch
---@class bufferline.GroupMembers
---@field [integer] {id: integer, index: integer}
---@field id? string
---@field priority? integer
---@field name? string
---@field hidden? boolean
---@field display_name? string

--- @class bufferline.GroupState
--- @field manual_groupings table<number, string>
--- @field user_groups table<string, bufferline.Group>
--- @field ordered bufferline.Group[]
--- @field components_by_group bufferline.GroupMembers[]

--- @class bufferline.Separators
--- @field sep_start bufferline.Segment[]
--- @field sep_end bufferline.Segment[]

---@alias GroupSeparator fun(group:bufferline.Group, hls: bufferline.Highlights, count_item: string): bufferline.Separators

---@class bufferline.Group
---@field public id? string used for identifying the group in the tabline
---@field public name? string 'formatted name of the group'
---@field public display_name? string original name including special characters
---@field public matcher? fun(b: {id: integer, name: string, path: string, modified: boolean, buftype: string}): boolean?
---@field public separator? {style: GroupSeparator}
---@field public priority? number
---@field public highlight? bufferline.HLGroup
---@field public icon? string
---@field public hidden? boolean
---@field public with? fun(self: bufferline.Group, overrides: bufferline.Group): bufferline.Group
---@field auto_close? boolean Collapse when switching groups

---@class bufferline.Measurement : bufferline.RenderContext
---@field name string
---@field label? string
---@field number? bufferline.Segment
---@field key? bufferline.Segment
---@field group? bufferline.Segment
---@field prefix? bufferline.Segment
---@field suffix string
---@field suffix_highlight? string
---@field clickable? boolean
---@field left_pad integer
---@field right_pad integer

---@class bufferline.Frame
---@field measured table<bufferline.Component, bufferline.Measurement>
---@field decorations table<integer, integer>
---@field width fun(text: string): integer
---@field current integer
---@field visible table<integer,boolean>
---@field options bufferline.Options
---@field highlights bufferline.Highlights
---@field cache table<string|false, table<integer, table<string, string>>>

---@class bufferline.RenderContext
---@field width fun(text: string): integer
---@field options bufferline.Options
---@field highlights bufferline.Highlights
---@field visibility bufferline.Visibility
---@field current_highlights {[string]: string}
---@field tab bufferline.TabElement
---@field is_picking boolean

---@class bufferline.SegmentAttribute
---@field __id? string
---@field global? boolean Wrap all segments in this component with the prefix and suffix
---@field prefix? string
---@field suffix? string
---@field escape? boolean Escape literal tabline format characters in this segment's text
---@field extends? {id: string, highlight: string?}[] Other segments to recolor by ID

---@class bufferline.Segment
---@field text? string
---@field highlight? string
---@field attr? bufferline.SegmentAttribute

---@class bufferline.Section
---@field items bufferline.Component[]
---@field length integer

---@class bufferline.State
---@field rendered_tab? integer Tab owning the cached jump order, nil when membership or groups changed
---@field components bufferline.Component[]? Focusable entries in jump order, before width clipping
---@field current_element_index number?
---@field is_picking boolean?
---@field visible_components bufferline.Component[]? Focusable entries that fit in the rendered line
---@field __components bufferline.Component[]? Full grouped list, including group markers and collapsed entries
---@field manual_tab_order? boolean Respect native tab order after a move or sort
---@field hovered? bufferline.Component
---@field visible_items? bufferline.Component[] Laid-out entries including group markers, for hit testing
---@field custom_sort number[]?
---@field left_offset_size number?
---@field right_offset_size number?

---@alias bufferline.Sorter fun(buf_a: bufferline.Buffer, buf_b: bufferline.Buffer): boolean

---@class bufferline.SorterOptions
---@field sort_by (string|function)?
---@field current_index integer?
---@field custom_sort integer[]? Explicit order from a manual move or session restore
---@field prev_components? bufferline.TabElement[]
---@field prev_ids? integer[]
