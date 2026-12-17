# Maintenance fork

This is a narrow maintenance fork of [akinsho/bufferline.nvim](https://github.com/akinsho/bufferline.nvim)
for [abhi-k9/nvim-config](https://github.com/abhi-k9/nvim-config). The base is
`655133c3b4c3e5e05ec549b9f8cc2894ac6f51b3` (v4.9.1). Upstream history,
authorship, README and GPL-3.0 license are retained. The diagnostic cache and its
regressions were adapted from abhi-k9/nvim-config. No runtime dependency is added.

The fork supports Neovim 0.12.0 and later. Linux CI covers 0.12.0, 0.12.6 and 0.13.0.
Windows and macOS CI check redraw navigation and diagnostics on 0.13.0.
The fork focuses on changes that serve nvim-config while maintaining upstream
command, click and theming compatibility. The config owns safe deletion and its
safe-close mappings.

## Following a redraw

For a runnable example and a map from features to their regression tests, see
the [contributor guide](CONTRIBUTING.md).

Start in `lua/bufferline.lua`. Its `setup()` installs the tabline expression,
commands and autocommands. When Neovim evaluates the expression, the local
`bufferline()` function builds one frame in this order.

1. In buffer mode, `nvim_bufferline()` collects the listed IDs once. Auto-hide
   uses the full count before `buffers.get_components()` applies the user's
   filter and saved order. Duplicate-name comparisons and displayed prefixes
   share a lazy path-split cache for this redraw. In tabs mode,
   `tabpages.get_components()` builds an
   entry per tabpage and combines diagnostics for its displayed buffers.
2. In buffer mode, `groups.render()` arranges entries into groups and sorts
   their members. `state.set()` derives the focusable list. Each entry receives
   its numeric jump position here, before the available width is known.
3. `ui.element()` resolves visibility once per entry. A redraw shares
   highlight names by group and visibility. `layout.clip()` keeps the
   active entry and trims the wider side. `segments.append()` emits the
   highlight and click regions of the entries that fit.
4. Commands in
   `lua/bufferline/commands.lua` use different views of the result.
   `:BufferLineGoToBuffer` uses the focusable order, `go_to(n)` uses the
   entries that fit, and `:BufferLineSelect` reads the full list so collapsed
   entries can still be selected.

The corresponding behavior is exercised in `tests/jump_positions_spec.lua`,
`tests/compact_spec.lua` and `tests/select_spec.lua`.

## Patch ledger

| Area | Patch scope |
| --- | --- |
| Redraw cost | One listed-buffer snapshot per frame. Widths and window visibility are frame-local. Duplicate names are partitioned by path suffix, to a maximum of ten parts. No disabled tab indicators are built. |
| Close actions | Group close resolves listed, accepted buffers in the live scope. Group, pick and bulk closes honor the configured action. A disabled or declined group close preserves pins. |
| Group lifecycle | Each setup builds a new ordered registry. Session persistence lives in `pins.lua`, label rendering in `group_view.lua`. Commands use buffer IDs only in buffer mode. |
| Layout | Two clipping boundaries preserve jump order. Literal prefixes, group labels and sidebar text escape percent signs. Hover counts group cells while skipping them as targets. |
| Pin persistence | Versioned JSON filename list; validate the complete payload; exact name index; repeated SessionLoadPost; owned autocmd group; stale pins cleared independently of other groups; invalid IDs, unnamed buffers, renames and wipes handled. |
| Public API | `is_pinned(bufnr)` on bufferline and bufferline.groups, without requiring a redraw. Use `toggle_pin(id)` and `close(id)` for menu actions and `get_elements({ refresh = true })` for a live snapshot. |
| Staged sessions | `restore_pins()` and `restore_order()` after a loader recreates hidden buffers. SessionLoadPost runs before the config's scope hook. Missing names remain available for the second pass. |
| Insertion order | Use the previous rendered position for insert-after-current. Preserve the order of existing buffers across redraws for insert-at-end, following upstream [#1056](https://github.com/akinsho/bufferline.nvim/pull/1056). |
| Tabpages | Moves and explicit sorts update native tab order. Filters receive the tab's window buffer list. Repeated splits contribute diagnostic counts once. |
| Diagnostics | Live counts by default. Dense batches use native severity counts with a coverage check. The optional `diagnostics_cache` tracks source changes, checks enablement on each read and reseeds after sessions. Call `refresh_diagnostics()` after a silent producer skips notifications. |
| Compact layout | Opt-in `options.compact` keeps the active filename visible when space runs short. The companion config enables it. |
| Buffer picker | `:BufferLineSelect` uses `vim.ui.select` to browse the current scope, including clipped buffers and collapsed groups. |
| Neovim compatibility | Backport [#1051](https://github.com/akinsho/bufferline.nvim/pull/1051), original commit `2ce76b44f9476ccd9b1a53ca932b86bf425dd9b6`, preserving Maria Solano's authorship. `vim.nonnil` when available, `vim.F.if_nil` otherwise. |
| CI | Read-only push/PR/manual checks; full action SHAs; exact Neovim/formatter/test-dependency revisions; job, process and per-file deadlines. No format commits, pushes, release automation or scheduled stress jobs. |

The invalid-buffer guard proposed in [#963](https://github.com/akinsho/bufferline.nvim/pull/963)
is covered by the pin implementation. [#1010](https://github.com/akinsho/bufferline.nvim/pull/1010)
was deliberately not adopted: dropping all diagnostics at 1,024 items violates
exact-count semantics. Neovim 0.13.0 exercises the native `vim.nonnil` API.
Both 0.12 builds exercise the fallback, and an injected API test covers selection.

## Sessions and migration

See `:help bufferline-pinning`, `:help bufferline.is_pinned()`,
`:help bufferline.restore_pins()`, `:help bufferline.restore_order()` and
`:help bufferline-diagnostics-cache`.

- Keep `sessionoptions+=globals` and startup loading before auto-session.
- Unambiguous single-filename legacy pin data is restored literally. Comma-separated
  legacy data cannot distinguish separators from commas in filenames; it is rejected
  with a warning. Re-pin and save those sessions. Never guess their old boundaries.
- Neovim 0.12-generated session files emit SessionLoadPre. Re-save older session
  scripts, or make a custom loader emit that event before restoring globals. A
  script without it and without pin metadata cannot distinguish an inherited global.
- The nvim-config post-restore hook calls `restore_pins()` and `restore_order()`
  after scope restoration and visibility reconciliation.
- Replace the guarded config boundary's private query with `is_pinned(bufnr)`;
  retain its snapshot validation, deduplication, visibility checks and safe deletion.
- Map `ui.bufferline_diagnostic_cache` to `options.diagnostics_cache`; remove
  `config.bufferline_diagnostics` and its getter-override setup/disposal hook only
  with the fork pin. Keep the existing opt-out setting and indicator formatter.
- Prepare repository/spec and lockfile changes together. Do not combine a rollback
  to upstream with the adapter removals: restore the old config integration too.
  Back up sessions before adoption, since upstream cannot decode the new pin format.

The config integration, based on `c287c4e` (including `e09c9a6`), was published
and adopted after explicit authorization on 2026-11-09. Both `main` branches
were fast-forwarded: this fork to `4e964066ed10eb61f7b42b634f9b0877047eccdd`
and nvim-config to `6d5a6dba83650e7663b70195758003ab1e05b77f`. The config pinned
that fork revision at publication. No force-push or PR was used. The verification
below records the checks performed before publication.

## Redraw and command verification

The fork suite covers the supported Neovim matrix. For changes involving
group membership, close commands or display modes, start with
[mode boundaries](tests/mode_boundaries_spec.lua). For changes to the draw
path, run [layout](tests/layout_spec.lua), [duplicate paths](tests/duplicates_spec.lua),
[cached diagnostics](tests/diagnostic_cache_spec.lua) and the
[redraw fixtures](CONTRIBUTING.md#run-the-checks). The
[help tests](tests/help_spec.lua) compare the documented defaults with setup.

The [diagnostic benchmark and results](tests/manual/diagnostic_bench.md)
compare the host pin with the redraw changes at 100, 500 and 1,000 buffers.
The [lifecycle tests](tests/diagnostic_lifecycle_spec.lua) cover sources,
session restoration, clipping, click targets and suppressed change events.

### Linux redraw measurements, Neovim 0.13.0

On 2026-12-13 the manual fixtures compared `f24204c` to the runtime at
`4e9647e`. These are local timings in milliseconds. Redraw rows are medians
of 240 samples per version at 120 columns, alternating checkout order over
four runs with 20 warm-ups each. Timing includes the complete expression.

| Total | Listed | Filename | Before | After |
| ---: | ---: | --- | ---: | ---: |
| 10 | 10 | Distinct | 0.190 | 0.127 |
| 50 | 50 | Distinct | 0.766 | 0.392 |
| 100 | 100 | Distinct | 1.556 | 0.767 |
| 500 | 500 | Distinct | 12.284 | 3.630 |
| 1,000 | 1,000 | Distinct | 31.483 | 7.341 |
| 400 | 50 | Distinct | 0.792 | 0.473 |
| 400 | 50 | init.lua | 0.909 | 0.580 |
| 400 | 400 | init.lua | 10.019 | 3.897 |
| 1,000 | 1,000 | init.lua | 38.317 | 10.453 |

Eight of nine benchmark hashes matched. In the 400/50 repeated case,
budgeting the three spaces in each truncation marker exactly fits a fourth
entry (position 27). The right count falls from 24 to 23. All 12 navigation
stages passed. The only raw parity change was the tabs-mode close control,
which now targets the configured handler with the active tab handle.

A separate instrumented 1,000-entry frame reduced current-buffer queries
from 1,500 to one, bufwinnr calls from 999 to zero and measured width calls
from 17,010 to 3,010. Lua heap growth with collection paused went from
about 7.8 to 3.3 MiB. Directory checks remain live (1,000 per frame)
because the filesystem can change without a buffer event.

The workload rows average two run medians per revision in alternating
order. Each run timed 60 operations after 20 warm-ups. These measure the
operation plus redraw. The LSP case measures drawing with two initialized
Pyright 1.1.414 clients attached, excluding server startup and analysis.

| Workload | Before | After |
| --- | ---: | ---: |
| Switch between two of 100 buffers | 1.535 | 0.713 |
| Switch between two tabs, 200 buffers | 4.663 | 1.861 |
| Same with scope.nvim 0342fc3, 100 listed per tab | 12.481 | 2.130 |
| Directory sort, groups, pins and filter, 334 of 500 accepted | 12.768 | 3.224 |
| Resize between 32 and 180 columns | 3.567 | 1.547 |
| Alternate default and habamax | 4.797 | 4.415 |
| Replace 100 of 10,000 diagnostics, live | 9.840 | 8.085 |
| Same update, cached | 2.236 | 1.328 |
| Two attached LSP clients, 100 buffers | 1.668 | 0.898 |

### Linux redraw measurements, Neovim 0.12.6

The table compares `a633ad5` with the renderer in `c09401a`. Each cell is
the median of 360 full redraws in milliseconds at 120 columns, alternating
checkout order across six runs. Each process warmed up for 20 frames.
All three raw tabline hashes and all 12 navigation snapshots matched.
These are local measurements and will vary across machines.

| Total buffers | Listed | Names | Before (ms) | After (ms) |
| ---: | ---: | --- | ---: | ---: |
| 10 | 10 | Distinct | 0.416 | 0.221 |
| 400 | 50 | Distinct | 1.730 | 0.981 |
| 400 | 50 | init.lua | 1.924 | 1.063 |

A separate comparison added one change at a time to the preceding row.
Small differences include timing noise. The two 400-buffer columns below
have 50 listed entries.

| Stage | 10 distinct | 400 distinct | 400 repeated |
| --- | ---: | ---: | ---: |
| Base | 0.398 | 1.742 | 1.874 |
| Command, setup and collector fixes | 0.396 | 1.695 | 1.777 |
| Resolve visibility once | 0.368 | 1.461 | 1.518 |
| Skip unused indicators | 0.347 | 1.466 | 1.538 |
| Clip by index | 0.371 | 1.457 | 1.522 |
| Serialize into one list | 0.300 | 1.340 | 1.459 |
| Partition duplicate paths | 0.319 | 1.355 | 1.448 |
| Reuse frame highlights and options | 0.226 | 0.962 | 1.051 |

At 50 listed entries the suffix change alone had little effect. With all
400 buffers listed and named init.lua it reduced the median from 18.01 to
14.06 ms across four alternating runs. The end-to-end figure also includes
the final group, hover and custom-area changes.

## Historical integration verification (2026-11-09)

Four pin regressions failed on the original revision before fixes: pattern lookup,
comma-fragment mispinning, repeated session restore, duplicate setup handlers.
An attached-UI fresh-process probe subsequently reproduced loss of a hidden scoped
pin; the staged restore API and config hook address that ordering defect.

- Final complete suite: **109 passed, 0 failures/errors** on each of Neovim
  **0.12.0** and **0.12.6**. Runs are sequential, with 10s per file and 120s overall.
- Config integration: **27 focused tests passed** using isolated module initialization:
  public pin boundary (5), cache option (2), safe deletion (4), menu splits (4),
  scope/session persistence (9), session debugger cleanup (3).
- Attached Neovim UI (`nvim_ui_attach`, ext_linegrid), 0.12.6/Linux: scoped/global
  modes, pinned-first/manual order, first/last/cycle and letter navigation, all four
  severities, keyboard menu, real Neovim mouse-input dispatch, unsaved text protection,
  Catppuccin's four flavors, icons on/off, Neo-tree filetype/window offsets, 180/48-column
  layouts, and fresh-process session restore followed by A -> B -> A with a hidden pin.
- StyLua 2.3.1 read-only checks, shell syntax, YAML/action-pin inspection and
  `git diff --check` passed. GitHub-hosted Actions were not run (nothing was pushed).

The normal suite was run at the initial completed implementation and once again
after the UI probe exposed the staged-session issue. Intervening checks were focused.
The original integration used no benchmark or recurring stress workload.

### Reproduce

```sh
bash scripts/bootstrap-tests.sh
NVIM_BIN=/path/to/nvim bash scripts/test.sh
NVIM_BIN=/path/to/nvim bash scripts/test.sh tests/pins_spec.lua
stylua --check lua tests
```

Test dependencies are Plenary `74b06c6c75e4eeb3108ec01852001636d85a932b` and
Devicons `ec309a0eaff6ea967e58c275996155ab5c16938d`. The bootstrap does not
replace existing checkouts at unexpected revisions; tests never download plugins.

## Optional attached UI probe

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
deadline. Only a synthetic project, including its native session files,
is shared between processes. The runner prints a summary and writes one
JSON file per phase with the captured screen. Temporary project paths in
the results expire when the runner exits.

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

## Upstream reconciliation

Keep `upstream` pointed at akinsho/bufferline.nvim. On a deliberate update, compare
upstream changes against this ledger, rerun the focused regressions on the proposed
base, then the bounded complete suite and affected UI probes. Prefer upstream's
implementation when it supplies equivalent behavior and public contracts. Drop
superseded patches individually after parity verification; migrate session formats
and config hooks explicitly. Send fixes upstream only when authorized. Do not merge
unrelated feature/ordering changes or silently follow moving branches/nightly builds.
