# Developing bufferline.nvim

## Run the checkout

Start with Git and Neovim 0.12 or later. From a shell, open two files from this
fork with your personal configuration disabled. The runtime path points at the
checkout, so restarting this command picks up your edits.

```sh
git clone https://github.com/abhi-k9/bufferline.nvim.git
cd bufferline.nvim
nvim --clean -n -i NONE \
  --cmd 'lua vim.opt.runtimepath:prepend(vim.fn.getcwd())' \
  -c 'lua require("bufferline").setup({ options = { show_buffer_icons = false, numbers = function(n) return tostring(n.jump_position) end } })' \
  README.md CONTRIBUTING.md
```

Type `:next` to visit `CONTRIBUTING.md`, then `:BufferLineTogglePin`. The pinned file
moves to the first position and gets the label `1`. Use `:BufferLineGoToBuffer 2`
to return to `README.md`. This exercise works with just the checkout.

## Trace a numeric jump

1. Neovim evaluates the `tabline` expression installed by `setup()`. In buffer
   mode, `nvim_bufferline()` gets the listed buffer IDs once. Auto-hide uses
   their full count. The renderer passes that same list to the user's filter.
   Tabs mode starts from Neovim's tabpage handles. [Entry point](lua/bufferline.lua)
2. The collector builds each entry and assigns its original number for the
   `ordinal` label. Grouping and sorting determine where it will appear.
   Pinning changes this order. [Buffer collector](lua/bufferline/buffers.lua) ·
   [Groups](lua/bufferline/groups.lua) · [Sorting](lua/bufferline/sorters.lua)
3. The renderer assigns each focusable entry a one-based `jump_position`
   before laying out the line. The formatter in the example prints that value.
   At a narrow width, entries clipped from the screen keep their jump positions.
   [Number labels](lua/bufferline/numbers.lua) · [Layout](lua/bufferline/layout.lua)
4. `:BufferLineGoToBuffer 2` looks up position 2 and opens the stored ID. In
   buffer mode the ID is a buffer number. In tabs mode it is a tabpage handle,
   which stays with its tab when the user rearranges tabs.
   [Commands](lua/bufferline/commands.lua) · [Jump tests](tests/jump_positions_spec.lua)

Choose the state list that matches the operation you are changing. All four
are built from the current render. [State](lua/bufferline/state.lua)

| List | Contents | Example reader |
| --- | --- | --- |
| `state.__components` | Full grouped list, including group markers and collapsed entries | `:BufferLineSelect` offers every buffer or tab in scope |
| `state.components` | Focusable entries outside collapsed groups, before width clipping | `:BufferLineGoToBuffer` |
| `state.visible_components` | Focusable entries that fit on screen | `require("bufferline").go_to(n)` |
| `state.visible_items` | Entries and group markers that fit on screen | Mouse hit testing |

## Trace an order change

[Order](lua/bufferline/order.lua) stores buffer IDs in a Neovim tab variable
when `tab_local_order` is enabled. Neovim owns its lifetime. No Scope import
or tab-number map is needed. The default uses `state.custom_sort`. The
collector intersects the chosen order with listed, accepted IDs. A move
replaces the visible slots so filtered and collapsed entries can return.
Pin membership stays in the group registry. Insertion modes reuse the sorter
with the active tab's previous IDs instead of retaining render objects.

Membership and group changes invalidate the cached jump order. A move,
cycle or absolute jump before redraw collects live entries when needed.
Scope unlists buffers before BufDelete, while native deletion fires the event
with the buffer still listed. Only real deletion or wiping removes positions
across tabs. Keep work over inactive tabs out of redraws and relisting.

Session writes record filenames by display order. The staged restore resolves
them again after the loader recreates hidden buffers. Run
`bash scripts/test.sh tests/tab_order_spec.lua` for permutations, filters,
reloads and legacy sessions. The native parity probe also checks shared IDs
after moving a tab and restoring the order on Neovim 0.13.

## Follow a redraw through the renderer

Each redraw starts with new entries and a fresh highlight cache. The renderer
resolves visibility once per entry and shares highlight names within a group
and visibility state. Keep the shared highlight tables read-only. Styles
specific to one entry belong on its segments.

- [Duplicate names](lua/bufferline/duplicates.lua) partitions matching names
  by path suffix. Identical paths share one depth. The split cache expires at
  the next collection, so a rename needs no invalidation hook. Windows paths
  can contain both separator styles in one buffer name. On POSIX a backslash
  belongs to the filename. Keep both cases in the [prefix tests](tests/duplicates_spec.lua).
- [UI](lua/bufferline/ui.lua) measures entries in cells and builds click
  regions, spacing and icon highlights only for entries that fit. The current
  tab's window map and glyph widths live for one frame. [Layout](lua/bufferline/layout.lua)
  clips the wider side by moving its outer boundary. Only then can the
  renderer pick the final separators. Keep number and diagnostic formatters
  in the measurement step. A clipped label still affects scrolling and
  a second callback could return different text.
- [Diagnostics](lua/bufferline/diagnostic_cache.lua) counts dense batches
  without copying their messages. The buffer and source counts must add up
  to the unfiltered total before enablement is applied. Otherwise the full
  record scan supplies missing pairs. Enablement can change without an
  event, so even the opt-in cache checks each occupied pair on every read.
  CoC publishes a complete list asynchronously. [Its adapter](lua/bufferline/diagnostics.lua)
  summarizes the latest reply once and ignores stale replies. Test it
  without a running CoC service in the [request tests](tests/coc_request_order_spec.lua).
- [Segments](lua/bufferline/segments.lua) applies highlight extensions and
  click regions. Mark literal text with `attr.escape = true`. Escaping a
  percent sign before measuring it would count an extra cell.

## Find the code for a change

| If you are changing… | Start here | Related check |
| --- | --- | --- |
| An option or its default | [Config](lua/bufferline/config.lua), [Lua type annotations](lua/bufferline/types.lua), [user help](doc/bufferline.txt) | [Config tests](tests/config_spec.lua) |
| An entry's name, duplicate prefix or representative buffer in tabs mode | [Models](lua/bufferline/models.lua), [duplicates](lua/bufferline/duplicates.lua), [tabpages](lua/bufferline/tabpages.lua) | [Duplicate names](tests/duplicates_spec.lua), [tabpages](tests/tabpages_spec.lua) |
| Available width, highlights or sidebar offsets | [UI](lua/bufferline/ui.lua), [highlights](lua/bufferline/highlights.lua), [offsets](lua/bufferline/offset.lua) | [Compact layout](tests/compact_spec.lua), [offsets](tests/offset_spec.lua) |
| Mode changes, grouping and group close | [Commands](lua/bufferline/commands.lua), [group registry](lua/bufferline/groups.lua), [labels](lua/bufferline/group_view.lua) | [Mode boundaries](tests/mode_boundaries_spec.lua), [close targets](tests/close_targets_spec.lua) |
| A pin or manual order that must survive a restart | [Pin restore](lua/bufferline/pins.lua), [order restore](lua/bufferline/utils/init.lua) | [Pin sessions](tests/pins_spec.lua), [order sessions](tests/session_order_spec.lua) |
| Diagnostic counts or updates | [Providers](lua/bufferline/diagnostics.lua), [Neovim cache](lua/bufferline/diagnostic_cache.lua) | [Cache invalidation](tests/diagnostic_cache_spec.lua), [CoC reply ordering](tests/coc_request_order_spec.lua) |
| Callbacks that survive a second `setup()` | [Setup](lua/bufferline.lua), [hover](lua/bufferline/hover.lua) | [Handler ownership](tests/setup_ownership_spec.lua), [deferred redraws](tests/ui_lifecycle_spec.lua) |

## Run the checks

From the checkout root, use Bash and GNU `timeout` (part of coreutils) for
the test scripts. The bootstrap stages two pinned plugins under `.tests/`
and verifies their revisions. You can retry interrupted downloads. If an
existing checkout has a different revision, inspect local changes before
moving it aside. After bootstrap the test runner works offline. Set
`NVIM_BIN` to an executable path to select a specific Neovim build.

```sh
bash scripts/bootstrap-tests.sh
bash scripts/test.sh tests/jump_positions_spec.lua
bash scripts/test.sh
stylua --check --config-path=stylua.toml lua/ tests/
```

[CI](.github/workflows/ci.yaml) runs the suite on Linux with Neovim 0.12.0,
0.12.6 and 0.13.0 and checks formatting with StyLua 2.3.1. Windows and macOS
also run the standalone navigation, event and mixed-source diagnostic probes
on 0.13.0. Timing differences never fail CI.

For a redraw change, the parity probe checks the raw tabline and navigation
after renaming, filtering, pinning, reordering and switching tabs. Run this
probe from the same directory with each checkout path to compare its JSON
output byte for byte. The benchmark emits 60 timings in milliseconds after 20
warm-up redraws at 120 columns.

```sh
nvim --headless -u NONE -i NONE -l tests/manual/redraw_parity.lua .
nvim --headless -u NONE -i NONE -l tests/manual/redraw_bench.lua . 10 10 distinct
nvim --headless -u NONE -i NONE -l tests/manual/redraw_bench.lua . 400 50 distinct
nvim --headless -u NONE -i NONE -l tests/manual/redraw_bench.lua . 400 50 repeated
```

The arguments are checkout, total buffers, listed buffers and naming pattern.
Use the same Neovim build and working directory, alternate checkout order and
compare the `sha256` values before comparing median `samples_ms`. To exercise
the duplicate search at larger scale, try `400 400 repeated`. For a change
to diagnostic rendering, also run `bash scripts/test.sh tests/diagnostic_cache_spec.lua`
and `bash scripts/test.sh tests/diagnostic_lifecycle_spec.lua`. The latter
starts a fresh Neovim to test `OptionSet`, which Neovim skips during startup.
The [diagnostic benchmark](tests/manual/diagnostic_bench.md) covers paired
live and cached timings, allocation probes and individual rendering phases.

For a complete size sweep use 10, 50, 100, 500 and 1000 as both counts.
Run the following workloads with the same checkout argument on each revision.
Each sample includes an operation and the resulting tabline expression.
The last two commands need an existing scope.nvim checkout and the Pyright
language server respectively. The test starts two clients for a synthetic
Python buffer. Run these commands from a disposable directory.

```sh
checkout=$PWD
scratch=$(mktemp -d)
cd "$scratch" || exit 1
for scenario in switch tabs groups resize colors live cached; do
  nvim --headless -u NONE -i NONE -l "$checkout/tests/manual/workload_bench.lua" "$checkout" "$scenario"
done
nvim --headless -u NONE -i NONE -l "$checkout/tests/manual/workload_bench.lua" "$checkout" scope /path/to/scope.nvim
nvim --headless -u NONE -i NONE -l "$checkout/tests/manual/workload_bench.lua" "$checkout" lsp /path/to/pyright-langserver
cd "$checkout" || exit 1
```

The diagnostic cases construct independent objects for every buffer and
verify exactly 100 owners with 100 diagnostics each before warm-up. Each
iteration replaces one buffer's batch. The count and severity assertion
runs outside the timed interval. Preserve these checks when editing the fixture.
Inspect mismatched hashes with the optional raw-output argument to
`redraw_bench.lua` and explain any intentional layout or click-region change.

## Check host integration separately

The standalone suite, diagnostic benchmarks and redraw fixtures need no
host configuration. Run `bash scripts/test.sh tests/ui_probe_spec.lua` to
check menu dispatch with a synthetic mapping.

The [runner](tests/manual/run_ui.py) starts an embedded Neovim with a
180-column UI and resizes it to 48 columns. Use Neovim 0.13.0 or later for
the current host, Python 3 with `msgpack`, and the Devicons checkout from
`bash scripts/bootstrap-tests.sh`. The standalone suite still supports 0.12.0.

Use a trusted [nvim-config](https://github.com/abhi-k9/nvim-config) checkout.
The probe executes its UI and session specs directly, skips the host init
and private local configuration, and loads Bufferline from this checkout.
Prepare [Scope](https://github.com/abhi-k9/scope.nvim) and
[Catppuccin](https://github.com/catppuccin/nvim) at the revisions in that
host's `lazy-lock.json`. The runner installs nothing and leaves the checkouts
alone. From the fork root, verify the fixture revisions and run all phases.

```sh
host=/path/to/nvim-config
scope=/path/to/scope.nvim
theme=/path/to/catppuccin
output=$(mktemp -d)
python3 - "$host" "$scope" "$theme" <<'PYTHON' &&
import json, pathlib, subprocess, sys
host, scope, theme = sys.argv[1:]
lock = json.loads((pathlib.Path(host) / "lazy-lock.json").read_text())
for key, path in (("scope.nvim", scope), ("catppuccin", theme)):
    head = subprocess.check_output(["git", "-C", path, "rev-parse", "HEAD"], text=True).strip()
    assert head == lock[key]["commit"], f"{key} checkout differs from the host lockfile"
PYTHON
python3 tests/manual/run_ui.py --nvim /path/to/nvim \
  --config "$host" --scope "$scope" --theme "$theme" --output "$output"
```

Each phase gets a fresh process, HOME, XDG directories and a 45-second
deadline. The child inherits only system and locale settings. Processes
share a synthetic project and its native session files. The runner prints a
summary and writes one JSON file per phase with a screen capture. The
temporary paths expire on exit. Redact local paths before sharing results.

- `scoped` and `global` check visibility across tabs, splits, pin order,
  keyboard navigation, diagnostic invalidation, modified text, reopening,
  theme changes and repeated setup. For `--phases global` omit `--scope`.
- The [menu probe](tests/manual/ui_menu.lua) installs the host's declared
  normal-mode `<leader>bm` mapping and sends those keys. It then uses real
  mouse input to select another buffer and right-click the original one.
  Each menu must name the intended file and close with `q`. Keep the two
  routes independent so an absent mapping cannot pass via a mouse callback.
- `--phases save,restore` runs both processes in one invocation. The host's
  session hooks save tab membership and restore pins and order. Switching
  A → B → A checks for stale pins and an exact match on `hidden,[%]#pin.lua`.

The full host run is opt-in. CI exercises the shortcut and menu checks
with a [synthetic spec](tests/ui_probe_spec.lua). The attached probe models
Neo-tree with a window and filetype and calls the session hooks around
native sessions. Full plugin startup, physical input, terminal fonts,
clipboard integration and running CoC services are outside its coverage.
