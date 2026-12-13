> Maintenance fork for abhi-k9/nvim-config. See [FORK.md](FORK.md) for the
> patch list, public APIs, validation, migration and upstream reconciliation.
> To run the checkout, trace a redraw, or run the tests, start with the [contributor guide](CONTRIBUTING.md).
> Based on [akinsho/bufferline.nvim](https://github.com/akinsho/bufferline.nvim).

[![CI](https://github.com/abhi-k9/bufferline.nvim/actions/workflows/ci.yaml/badge.svg)](https://github.com/abhi-k9/bufferline.nvim/actions/workflows/ci.yaml)

<h1 align="center">
  bufferline.nvim
</h1>

<p align="center">A <i>snazzy</i> 💅 buffer line (with tabpage integration) for Neovim built using <b>lua</b>.</p>

![Demo GIF](https://user-images.githubusercontent.com/22454918/111992693-9c6a9b00-8b0d-11eb-8c39-19db58583061.gif)

<!--toc:start-->

- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Configuration](#configuration)
- [Features](#features)
  - [Alternate styling](#alternate-styling)
  - [Hover events](#hover-events)
  - [Underline indicator](#underline-indicator)
  - [Tabpages](#tabpages)
  - [LSP indicators](#lsp-indicators)
  - [Groups](#groups)
  - [Sidebar offsets](#sidebar-offsets)
  - [Numbers](#numbers)
  - [Picking](#picking)
  - [Compact mode](#compact-mode)
  - [Pinning](#pinning)
  - [Unique names](#unique-names)
  - [Close icons](#close-icons)
  - [Re-ordering](#re-ordering)
  - [Custom areas](#custom-areas)
- [How do I see only buffers per tab?](#how-do-i-see-only-buffers-per-tab)
- [Caveats](#caveats)
- [FAQ](#faq)
<!--toc:end-->

This plugin shamelessly attempts to emulate the aesthetics of GUI text editors/Doom Emacs.
It was inspired by a screenshot of DOOM Emacs using [centaur tabs](https://github.com/ema2159/centaur-tabs).

## Requirements

- Neovim 0.12.0 or later, including 0.13. Linux CI tests 0.12.0, 0.12.6, and 0.13.0.
- For filetype icons, install `nvim-tree/nvim-web-devicons` and use a [Nerd Font](https://github.com/ryanoasis/nerd-fonts). Filetype icons are optional.

## Installation

With **lazy.nvim**, add this entry to your plugin specs. Lazy passes `opts` to
`require("bufferline").setup()` when it loads the plugin.

```lua
{
  "abhi-k9/bufferline.nvim",
  branch = "main",
  dependencies = { "nvim-tree/nvim-web-devicons" }, -- optional filetype icons
  init = function() vim.opt.termguicolors = true end,
  opts = {},
}
```

With **packer.nvim**, declare the fork in your startup function.

```lua
use {
  "abhi-k9/bufferline.nvim",
  branch = "main",
  requires = "nvim-tree/nvim-web-devicons",
  config = function()
    vim.opt.termguicolors = true
    require("bufferline").setup()
  end,
}
```

With **vim-plug**, put these lines between your existing `plug#begin()` and
`plug#end()` calls, then run `:PlugInstall`.

```vim
Plug 'nvim-tree/nvim-web-devicons'
Plug 'abhi-k9/bufferline.nvim', { 'branch': 'main' }
```

After `plug#end()`, enable colors from your colorscheme and initialize the plugin.

```vim
set termguicolors
lua require("bufferline").setup()
```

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

## Features

- Colours derived from colorscheme where possible.

- Sort buffers by `extension`, `directory` or pass in a custom compare function

- Configuration via lua functions for greater customization.

#### Alternate styling

##### Slanted tabs

![slanted tabs](https://user-images.githubusercontent.com/22454918/111992989-fec39b80-8b0d-11eb-851b-010641196a04.png)

**NOTE**: some terminals require special characters to be padded so set the style to `padded_slant` if the appearance isn't right in your terminal emulator. Please keep in mind
though that results may vary depending on your terminal emulator of choice and this style might not work for all terminals

##### Sloped tabs

![sloped tabs](https://user-images.githubusercontent.com/22454918/220115787-0ba2264f-1cf5-4f18-a322-7c7cfa3d8f42.png)

see: `:h bufferline-styling`

---

#### Hover events

![hover-event-preview](https://user-images.githubusercontent.com/22454918/189106657-163b0550-897c-42c8-a571-d899bdd69998.gif)

see `:help bufferline-hover-events` for more information on configuration

---

#### Underline indicator

<img width="1355" alt="Screen Shot 2022-08-22 at 09 14 24" src="https://user-images.githubusercontent.com/22454918/185873089-2ae20db0-f292-4d96-afe4-ef0683a60709.png">

**NOTE**: as with the above your mileage will vary based on your terminal emulator. The screenshot above was achieved using kitty nightly (as of August 2022), with increased
underline thickness and an increased underline position so it sits further from the text

---

#### Tabpages

<img width="800" alt="Screen Shot 2022-03-08 at 17 39 57" src="https://user-images.githubusercontent.com/22454918/157337891-1848da24-69d6-4970-96ee-cf65b2a25c46.png">

Set `options.mode = "tabs"` to show one entry per Neovim tabpage.

| Behavior | Buffer mode | Tabs mode |
| --- | --- | --- |
| Entry ID passed to callbacks | Buffer number | Stable tabpage handle |
| Moves and sort commands | Reorder buffers within the line | Change native tab order |
| Pins and group commands | Act on buffers in scope | No effect |
| Default close action | Force-delete a buffer | Close a tab, keeping the last one open |
| Auto-hide with `always_show_bufferline = false` | Counts listed buffers before filtering | Counts tabpages |

`:BufferLineTabRename 2 Docs` renames the second tab in the current order.
`:BufferLineGoToBuffer 2` jumps to the second focusable entry in either mode.
Neither command takes a stable ID. See `:help bufferline-tabpages`.

---

#### LSP indicators

![LSP Indicator](https://user-images.githubusercontent.com/22454918/113215394-b1180300-9272-11eb-9632-8a9f9aae99fa.png)

Set `options.diagnostics` to `"nvim_lsp"` for Neovim diagnostics or `"coc"`
for coc.nvim. By default the label color reflects severity. Add
`options.diagnostics_indicator` to display a count. To keep active, pinned and
inactive label colors while coloring only the badge, also set
`options.diagnostics_highlight_name = false`. Set
`options.diagnostics_cache = true` to reuse Neovim severity counts between
redraws. See `:help bufferline-diagnostics-cache` for invalidation rules.

<details>
  <summary><b>snippet</b></summary>

```lua
-- rest of config ...

-- count covers all severities. level is the highest severity present.
-- diagnostics_dict holds counts by severity (error, warning, info, hint).
diagnostics_indicator = function(count, level, diagnostics_dict, context)
  local icon = level:match("error") and " " or " "
  return " " .. icon .. count
end

```

</details>

![diagnostics_indicator](https://user-images.githubusercontent.com/4028913/112573484-9ee92100-8da9-11eb-9ffd-da9cb9cae3a6.png)

<details>
  <summary><b>snippet</b></summary>

```lua

diagnostics_indicator = function(count, level, diagnostics_dict, context)
  local s = " "
  for e, n in pairs(diagnostics_dict) do
    local sym = e == "error" and " "
      or (e == "warning" and " " or " ")
    s = s .. n .. sym
  end
  return s
end
```

</details>

See `:help bufferline-highlights` for label colors. This example hides the
indicator on the current entry while preserving severity colors.

```lua
diagnostics_indicator = function(count, level, diagnostics_dict, context)
  if context.buffer:current() then
    return ''
  end

  return ''
end
```

![current](https://user-images.githubusercontent.com/58056722/119390133-e5d19500-bccc-11eb-915d-f5d11f8e652c.jpeg)
![visible](https://user-images.githubusercontent.com/58056722/119390136-e66a2b80-bccc-11eb-9a87-e622e3e20563.jpeg)

The first bufferline shows `diagnostic.lua` as the currently opened `current` buffer. It has LSP reported errors, but they don't show up in the bufferline.
The second bufferline shows `500-nvim-bufferline.lua` as the currently opened `current` buffer. Because the 'faulty' `diagnostic.lua` buffer has now transitioned from `current` to `visible`, the LSP indicator does show up.

---

#### Groups

![bufferline_group_toggle](https://user-images.githubusercontent.com/22454918/132410772-0a4c0b95-63bb-4281-8a4e-a652458c3f0f.gif)

Group related buffers by name, path or filetype. Click the label to collapse
a group, or run `:BufferLineGroupToggle Tests`. The first matching group wins.
`:BufferLineGroupClose Tests` applies the configured close action to listed
members accepted by the filter, including those in a collapsed group.
Pins in other scopes survive. See `:help bufferline-groups` for a complete
example with Tests, ungrouped files and Docs.

---

#### Sidebar offsets

![explorer header](https://user-images.githubusercontent.com/22454918/117363338-5fd3e280-aeb4-11eb-99f2-5ec33dff6f31.png)

Use `options.offsets` to reserve space above a sidebar by filetype. See `:help bufferline-offset`.

---

#### Numbers

![bufferline with numbers](https://user-images.githubusercontent.com/22454918/119562833-b5f2c200-bd9e-11eb-81d3-06876024bf30.png)

Set `options.numbers` to `"buffer_id"`, `"ordinal"`, or `"both"` for built-in
labels. The default is `"none"`. For labels that track numeric jumps after
grouping and sorting, use the `jump_position` callback in [Configuration](#configuration).

![numbers](https://user-images.githubusercontent.com/22454918/130784872-936d4c55-b9dd-413b-871d-7bc66caf8f17.png)

see `:help bufferline-numbers` for more details

---

#### Unique names

![duplicate names](https://user-images.githubusercontent.com/22454918/111993343-6da0f480-8b0e-11eb-8d93-44019458d2c9.png)

---

#### Close icons

![close button](https://user-images.githubusercontent.com/22454918/111993390-7a254d00-8b0e-11eb-9951-43b4350f6a29.gif)

---

#### Re-ordering

![re-order buffers](https://user-images.githubusercontent.com/22454918/111993463-91643a80-8b0e-11eb-87f0-26acfe92c021.gif)

To restore manual order with `:mksession`, add `globals` to `sessionoptions` before saving.
The `persist_buffer_sort` option defaults to true.

---

#### Picking

![bufferline pick](https://user-images.githubusercontent.com/22454918/111993296-5bbf5180-8b0e-11eb-9ad9-fcf9619436fd.gif)

Run `:BufferLineSelect` to select buffers in the current scope, including buffers
clipped by width and buffers in collapsed groups. It uses your configured
`vim.ui.select` provider. The list shows jump positions, pins, unsaved edits
and directories for duplicate names. Set `clickable_trunc_markers = true` to
open it from either edge of the strip. For visible entries use
`:BufferLinePick` or `:BufferLinePickClose`. Press Esc to cancel.
Hosts with sidebars can set `options.open_buffer` and `left_mouse_command`
to the same function to choose an editor window for jumps and clicks.

---

#### Compact mode

Set `options.compact = true` to keep the active filename visible when the
normal layout is too wide. See `:help bufferline-compact`.

---

#### Pinning

<img width="899" alt="Screen Shot 2022-03-31 at 18 13 50" src="https://user-images.githubusercontent.com/22454918/161112867-ba48fdf6-42ee-4cd3-9e1a-7118c4a2738b.png">

Use `:BufferLineTogglePin` to keep the current buffer in the pinned group.
A context menu can call `require("bufferline").toggle_pin(bufnr)` without
changing the active window. Use `get_elements({ refresh = true })` to read
the latest jump order before a pending redraw.
With `:set sessionoptions+=globals`, named buffers can recover their pins
when a session is restored. See `:help bufferline-pinning`.

---

#### Custom areas

![custom area](https://user-images.githubusercontent.com/22454918/118527523-4d219f00-b739-11eb-889f-60fb06fd71bc.png)

see `:help bufferline-custom-areas`

## How do I see only buffers per tab?

Neovim shares its buffer list across tabs. To manage a separate list per tab,
use a scope manager such as [scope.nvim](https://github.com/tiagovla/scope.nvim).
For a display-only filter, see `:help bufferline-filtering`.

## Caveats

- This won't appeal to everyone's tastes. This plugin is opinionated about how the tabline
  looks, it's unlikely to please everyone.

- I want to prevent this becoming a pain to maintain so I'll be conservative about what I add.

- This plugin relies on some basic highlights being set by your colour scheme
  i.e. `Normal`, `String`, `TabLineSel` (`WildMenu` as fallback), `Comment`.
  It's unlikely to work with all colour schemes. You can either try manually overriding the colours or
  manually creating these highlight groups before loading this plugin.

- If the contrast in your colour scheme isn't very high, think an all black colour scheme, some of the highlights of
  this plugin won't really work as intended since it depends on darkening things.

## FAQ

- **Why isn't the bufferline appearing?**

  Run `:verbose set tabline? showtabline?` to see which plugin last set these
  options. With auto-hide enabled, open a second listed buffer or tab. Check
  `:ls` and `custom_filter` if individual entries are missing.

  If you are using `airline` make sure you set `let g:airline#extensions#tabline#enabled = 0`.
  If you are using `lightline` this also takes over the tabline by default and needs to be deactivated.

  If you are on Windows and use the GUI version of nvim (nvim-qt.exe) then also ensure, that `GuiTabline`
  is disabled. For this create a file called `ginit.vim` in your nvim config directory and put the line
  `GuiTabline 0` in it. Otherwise the QT tabline will overlay any terminal tablines.

- **Why did a session lose pins or ordering?**

  Check `:set sessionoptions?` for `globals` before saving the session.
  Pins use exact filenames, so unnamed buffers cannot be restored. If a loader
  recreates scoped buffers after `SessionLoadPost`, call `restore_pins()` and
  `restore_order()` once those buffers exist. See `:help bufferline-pinning`.

- **Why are there no diagnostic counts?**

  Check `:lua vim.print(vim.diagnostic.count(0))` for Neovim diagnostics.
  Enable the provider and supply a `diagnostics_indicator` function to
  display text. A nil or empty result leaves the severity color in place.

- **Doesn't this plugin go against the "vim way"?**

  This is much better explained by [buftablines's author](https://github.com/ap/vim-buftabline#why-this-and-not-vim-tabs).
  Please read this for a more comprehensive answer to this question. The short answer to this is
  buffers represent files in nvim and tabs, a collection of windows (or just one). Vim natively allows visualising tabs i.e. collections
  of window, but not just the files that are open. There are _endless_ debates on this topic, but allowing a user to see what files they
  have open doesn't go against any clearly stated vim philosophy. It's a text editor and not a religion 🙏.
  Obviously this won't appeal to everyone, which isn't really a feasible objective anyway.
