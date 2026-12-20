# Full tabline diagnostic benchmark

Use a fresh Neovim process per invocation. From the fork root, set `base` to
a separate checkout or an archive containing its `lua/` directory. Both
revisions must run the **same script** from the same disposable directory.

```sh
head=$PWD
base=$(realpath /path/to/baseline)
scratch=$(mktemp -d)
cd "$scratch" || exit 1
export HOME="$scratch"
export XDG_CONFIG_HOME="$scratch/config" XDG_DATA_HOME="$scratch/data"
export XDG_CACHE_HOME="$scratch/cache" XDG_STATE_HOME="$scratch/state"
for size in 100 500 1000; do
  for provider in live cached off; do
    for checkout in "$base" "$head" "$head" "$base"; do
      nvim --headless -u NONE -i NONE -l "$head/tests/manual/diagnostic_bench.lua" \
        "$checkout" "$size" "$provider" steady
    done
  done
done
```

The fixture uses 120 columns, distinct file names, icons off and one independent
batch of 100 diagnostics per buffer. It checks ownership before timing. The
active buffer is in the middle. Compare `sha256` for each pair and check
the count assertions before comparing times. Use the per-run median, nearest
rank p95 and min/max, or pool equal-sized runs using the sample arrays. There
are five warm-ups and 25 samples. Garbage collection runs normally.

- `steady` leaves diagnostics unchanged. `disabled` disables the entire
  namespace. `off` as the provider turns the plugin's diagnostic feature off.
- `mixed` splits each batch between two sources and disables the second on
  alternating buffers. `namespace` adds a second source at the active buffer
  and repeatedly changes its enablement.
- `updates` replaces 100 records each frame. `reset` alternates clearing and
  repopulating one buffer. `delete` wipes and recreates a buffer at the same path.
- `restore` replays session events with saved pins, manual order and a changed
  diagnostic batch. It measures the plugin hooks without filesystem or host costs.
- `sparse` gives just the active buffer diagnostics. `collapsed` moves all
  other entries into a hidden group.

`redraw` times the full tabline expression. `with_operation` includes the
producer or session action. Startup and initial cache seeding are outside the
samples. A separate redraw records API calls, visible entries, per-entry
render functions and approximate Lua heap growth with collection paused.
`released_kib` measures the heap released by clearing the published render
state after collection. Neither memory measure includes Neovim's native heap.
The probe restores its instrumentation before exiting.

Append `profile` after `steady` to collect 25 more samples in
`phases_ms`. This pass wraps six functions per redraw. It deliberately
avoids timing per-entry methods, where the timer cost would scale with
buffer count. The normal samples always run before instrumentation.

For a review, record both commit IDs, editor version, operating system,
scenario, buffer and diagnostic counts, and sample count. Compare live and
cached output for the same workload. A session restore deliberately discards
cached state. Report that cost separately from steady redraws. Keep timing
logs and machine-specific paths outside the checkout.
