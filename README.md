# bufferline.nvim

[![CI](https://github.com/abhi-k9/bufferline.nvim/actions/workflows/ci.yaml/badge.svg)](https://github.com/abhi-k9/bufferline.nvim/actions/workflows/ci.yaml)

Show listed buffers or Neovim tabpages in the tabline. Pin files, navigate
by position, or select a buffer by name even when it is off screen.

This maintenance fork of [akinsho/bufferline.nvim](https://github.com/akinsho/bufferline.nvim)
requires **Neovim 0.12.0 or newer**. It works with a standalone Neovim
configuration. Filetype icons are optional and use
[nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) and a
[Nerd Font](https://github.com/ryanoasis/nerd-fonts).

## Installation

With **lazy.nvim**, add this entry to your plugin specs. Lazy passes `opts` to
`require("bufferline").setup()` when it loads the plugin.

```lua
{
  "abhi-k9/bufferline.nvim",
  branch = "main",
  lazy = false, -- register session hooks during startup
  dependencies = { "nvim-tree/nvim-web-devicons" }, -- optional filetype icons
  init = function() vim.opt.termguicolors = true end,
  opts = {},
}
```

With another plugin manager, install `abhi-k9/bufferline.nvim` from
`main` and call `require("bufferline").setup()` after it loads. Enable
`termguicolors` for colors derived from your theme. After changing a theme
in place, run `:doautocmd ColorScheme` to refresh the palette. Theme overrides
are preserved by default. To restore sessions,
load Bufferline before sourcing the session.

## Usage

Open two files in the same Neovim instance, for example with `:edit first.lua`
and `:edit second.lua`. Each listed buffer gets an entry in the tabline.

| To do this | Run |
| --- | --- |
| Switch to the previous or next buffer in line order | `:BufferLineCyclePrev` or `:BufferLineCycleNext` |
| Jump to the first or last position in that order | `:BufferLineGoToBuffer 1` or `:BufferLineGoToBuffer -1` |
| Choose by name, including entries off-screen or in collapsed groups | `:BufferLineSelect` |
| Choose by a letter shown on the tabline | `:BufferLinePick` |
| Pin or unpin the current buffer | `:BufferLineTogglePin` |
| Move the current buffer one position | `:BufferLineMovePrev` or `:BufferLineMoveNext` |

**Closing buffers.** The default `bdelete %d` leaves unsaved edits open.
The close icon, right-click, pick, group and bulk closes use `close_command`.
Set it to `false` to disable them or supply a handler. An explicit
`right_mouse_command` takes precedence, for example to open a context menu.

## Configuration

With lazy.nvim, replace the empty `opts` table in the spec above with the table
passed to `setup` below. With a manually loaded plugin, use this call in your
Lua configuration.

```lua
require("bufferline").setup({
  options = {
    -- Keep the active filename on screen when the normal layout cannot fit it.
    compact = true,
    clickable_trunc_markers = true, -- click a hidden count to open the picker
    right_mouse_command = false, -- keep the close button, disable right-click
    -- Display the position accepted by :BufferLineGoToBuffer.
    numbers = function(item) return tostring(item.jump_position) end,
  },
})
```

For a copyable reference and callback arguments, see `:help bufferline-defaults`.
See `:help bufferline-mappings` for numeric jump mappings.

## Buffers and tabs

Neovim shares its buffer list across tabs. A tabpage is a layout of windows.
Set `options.mode = "tabs"` for one entry per tabpage. To keep the buffer
view while restricting which files appear, use `custom_filter` or a scope
manager. See `:help bufferline-filtering`.

| Behavior | Buffer mode | Tabs mode |
| --- | --- | --- |
| Entry ID passed to callbacks | Buffer number | Stable tabpage handle |
| Moves and sort commands | Reorder buffers within the line | Change native tab order |
| Pins and group commands | Act on buffers in scope | No effect |
| Default close action | Use `bdelete` and keep unsaved edits | Close a tab, keeping the last one open |
| Auto-hide with `always_show_bufferline = false` | Counts listed buffers before filtering | Counts tabpages |

`:BufferLineTabRename 2 Docs` renames the second tab in the current order.
`:BufferLineGoToBuffer 2` jumps to the second focusable entry in either mode.
Neither command takes a stable ID. See `:help bufferline-tabpages`.

## Independent buffer order in each tab

When using scope.nvim, set `options.tab_local_order = true` in Bufferline.
Moving a shared file to the front of one tab leaves its position in the
other tabs alone. Pins still apply everywhere the file is listed. Scope
controls which files appear. Bufferline works without Scope too.

The default is one order across tabs. This option only affects buffer mode.
See `:help bufferline-tab-local-order` for session setup.

## Diagnostics

Set `options.diagnostics` to `"nvim_lsp"` for Neovim diagnostics or `"coc"`
for coc.nvim. By default the label color reflects severity. Add
`options.diagnostics_indicator` to display a count. To keep active, pinned and
inactive label colors while coloring only the badge, also set
`options.diagnostics_highlight_name = false`. Set
`options.diagnostics_cache = true` to reuse Neovim severity counts between
redraws. See `:help bufferline-diagnostics-cache` for invalidation rules.

## Sessions

Add `globals` to `sessionoptions` before saving. Bufferline matches named
buffers by exact path. Back up older sessions before migrating. If a legacy
pin list contains commas, pin those files again and save the session.
Loaders that recreate hidden buffers after `SessionLoadPost` can call
`restore_pins()` and `restore_order()` once the buffers exist.
See `:help bufferline-pinning` for the session format and public APIs.

## Reference

| Task | Neovim help |
| --- | --- |
| Show or hide entries and customize labels | `:help bufferline-defaults` |
| Change colors, separators or hover actions | `:help bufferline-highlights`, `:help bufferline-styling`, `:help bufferline-hover-events` |
| Group, sort or select files | `:help bufferline-groups`, `:help bufferline-sorting`, `:help bufferline-pick` |
| Reserve space for a sidebar or custom text | `:help bufferline-offset`, `:help bufferline-custom-areas` |
| Configure clicks or a close handler | `:help bufferline-mouse-actions` |
| Integrate with another plugin | `:help bufferline-working-with-elements` |

## Troubleshooting

- **Why isn't the bufferline appearing?**

  Run `:verbose set tabline? showtabline?` to see which plugin last set these
  options. With auto-hide enabled, open a second listed buffer or tab. Check
  `:ls` and `custom_filter` if individual entries are missing.

  Disable competing tabline integrations in other plugins. In Neovim-Qt,
  use `GuiTabline 0` in `ginit.vim` to show the editor's tabline.

- **Why are there no diagnostic counts?**

  Check `:lua vim.print(vim.diagnostic.count(0))` for Neovim diagnostics.
  Enable the provider and supply a `diagnostics_indicator` function to
  display text. A nil or empty result leaves the severity color in place.

See the [full help](doc/bufferline.txt) for all commands and callbacks.
The [contributor guide](CONTRIBUTING.md) covers local tests, redraw benchmarks
and optional host integration. The diagnostic cache and its regression tests
were adapted from [nvim-config](https://github.com/abhi-k9/nvim-config).
The fork retains the upstream [GNU General Public License v3](LICENSE).
